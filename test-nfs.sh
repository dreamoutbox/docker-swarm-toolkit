#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Runs an end-to-end NFSv4.1 test across a Docker Swarm cluster:
#   1. Verifies Swarm nodes are Ready and Active.
#   2. Deploys a temporary global Swarm service mounting the NFS export via
#      Docker's local NFSv4.1 volume driver (hard, sec=sys, noatime).
#   3. Verifies every node can mount, write its marker file, and read every
#      other node's marker file over NFS.
#   4. Verifies root_squash on the NFS server (container root writes map to
#      nobody:nogroup, never root:root).
#   5. Cleans up the temporary service, config, and test files automatically.
#
# Example usage:
#   ./test-nfs.sh \
#     --host=<manager-public-ip> \
#     --nfs_server_private_ip=<nfs-server-private-ip> \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --expected_nodes=3

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="${SCRIPT_DIR}/scripts/shared"
SWARM_TEST_DIR="${SCRIPT_DIR}/scripts/subs/docker-swarm-test"
NFS_TEST_DIR="${SCRIPT_DIR}/scripts/subs/nfs-test"

# shellcheck source=scripts/shared/constants.sh
source "${SHARED_DIR}/constants.sh"
# shellcheck source=scripts/shared/log_info.sh
source "${SHARED_DIR}/log_info.sh"
# shellcheck source=scripts/shared/log_error.sh
source "${SHARED_DIR}/log_error.sh"
# shellcheck source=scripts/shared/validate_file_exists.sh
source "${SHARED_DIR}/validate_file_exists.sh"
# shellcheck source=scripts/shared/validate_positive_int.sh
source "${SHARED_DIR}/validate_positive_int.sh"
# shellcheck source=scripts/shared/validate_abs_path.sh
source "${SHARED_DIR}/validate_abs_path.sh"
# shellcheck source=scripts/shared/resolve_node_ssh_key.sh
source "${SHARED_DIR}/resolve_node_ssh_key.sh"
# shellcheck source=scripts/shared/remote_sudo_prefix.sh
source "${SHARED_DIR}/remote_sudo_prefix.sh"
# shellcheck source=scripts/shared/run_remote_command.sh
source "${SHARED_DIR}/run_remote_command.sh"
# shellcheck source=scripts/shared/get_ready_node_count.sh
source "${SHARED_DIR}/get_ready_node_count.sh"

host=""
ssh_key=""
ssh_user="$DEFAULT_SSH_USER"
nfs_server_private_ip=""
nfs_server_host=""
nfs_server_ssh_key=""
nfs_server_ssh_user=""
export_path="$DEFAULT_NFS_EXPORT_PATH"
expected_nodes="$DEFAULT_EXPECTED_NODES"
timeout_seconds="$DEFAULT_SMOKE_TIMEOUT"
image="$NFS_TEST_IMAGE"

while [[ $# -gt 0 ]]; do
  arg="$1"

  if [[ "$arg" == "-h" || "$arg" == "--help" ]]; then
    cat <<'EOF'
Usage: ./test-nfs.sh [OPTIONS]

Required options:
  --host=<ip>                        Swarm manager public IP used for SSH
  --nfs_server_private_ip=<ip>       NFS server VPC private IP mounted by containers
  --ssh_private_key=<path>           SSH private key for the manager node

Optional options:
  --ssh_user=<user>                  SSH username (default: root)
  --nfs_server_host=<ip>             NFS server public IP (default: same as --host)
  --nfs_server_ssh_private_key=<p>   NFS server SSH key (default: same as --ssh_private_key)
  --nfs_server_ssh_user=<user>       NFS server SSH user (default: same as --ssh_user)
  --export_path=<path>               NFS export path (default: /srv/nfs/docker-data)
  --expected_nodes=<N>               Minimum Ready/Active nodes expected (default: 1)
  --timeout=<seconds>                Max wait for probe completion (default: 60)
  --image=<image>                    Probe container image (default: alpine:3)
EOF
    exit 0
  fi

  if [[ "$arg" == --*=* ]]; then
    flag="${arg%%=*}"
    value="${arg#*=}"
  elif [[ "$arg" == --* && $# -ge 2 ]]; then
    flag="$arg"
    value="$2"
    shift
  else
    log_error "Invalid argument: ${arg}"
    exit 1
  fi

  case "$flag" in
    --host) host="$value" ;;
    --ssh_private_key) ssh_key="$value" ;;
    --ssh_user) ssh_user="$value" ;;
    --nfs_server_private_ip) nfs_server_private_ip="$value" ;;
    --nfs_server_host) nfs_server_host="$value" ;;
    --nfs_server_ssh_private_key) nfs_server_ssh_key="$value" ;;
    --nfs_server_ssh_user) nfs_server_ssh_user="$value" ;;
    --export_path) export_path="$value" ;;
    --expected_nodes) expected_nodes="$value" ;;
    --timeout) timeout_seconds="$value" ;;
    --image) image="$value" ;;
    *)
      log_error "Unknown option: ${flag}"
      exit 1
      ;;
  esac

  shift
done

if [[ -z "$host" || -z "$nfs_server_private_ip" ]]; then
  log_error "--host and --nfs_server_private_ip are required."
  exit 1
fi

nfs_server_host="${nfs_server_host:-$host}"
nfs_server_ssh_key="$(resolve_node_ssh_key "$nfs_server_ssh_key" "$ssh_key")"
nfs_server_ssh_user="${nfs_server_ssh_user:-$ssh_user}"

validate_file_exists "$ssh_key" "Manager SSH private key"
validate_file_exists "$nfs_server_ssh_key" "NFS server SSH private key"
validate_abs_path "$export_path" "--export_path"
validate_positive_int "$expected_nodes" "--expected_nodes"
validate_positive_int "$timeout_seconds" "--timeout"

log_info "Starting Docker Swarm NFSv4.1 test against manager ${host} (NFS server: ${nfs_server_private_ip})..."

"${SWARM_TEST_DIR}/check-nodes.sh" \
  --host="$host" \
  --ssh_private_key="$ssh_key" \
  --ssh_user="$ssh_user" \
  --expected_nodes="$expected_nodes"

ready_node_count="$(get_ready_node_count "$ssh_key" "$ssh_user" "$host")"
run_id="nfs-test-$(date -u '+%Y%m%d%H%M%S')-$$"
service_name="nfs-test-svc-${run_id}"
config_name="nfs-test-cfg-${run_id}"

# Always remove temporary Swarm resources and NFS marker files on exit.
trap '"${NFS_TEST_DIR}/cleanup-nfs-test.sh" --host="$host" --ssh_private_key="$ssh_key" --ssh_user="$ssh_user" --nfs_server_host="$nfs_server_host" --nfs_server_ssh_private_key="$nfs_server_ssh_key" --nfs_server_ssh_user="$nfs_server_ssh_user" --export_path="$export_path" --service="$service_name" --config="$config_name" --run_id="$run_id" || true' EXIT

"${NFS_TEST_DIR}/run-nfs-probe-service.sh" \
  --host="$host" \
  --ssh_private_key="$ssh_key" \
  --ssh_user="$ssh_user" \
  --nfs_server_private_ip="$nfs_server_private_ip" \
  --export_path="$export_path" \
  --service="$service_name" \
  --config="$config_name" \
  --run_id="$run_id" \
  --expected_tasks="$ready_node_count" \
  --image="$image" \
  --timeout="$timeout_seconds"

"${NFS_TEST_DIR}/verify-root-squash.sh" \
  --host="$nfs_server_host" \
  --ssh_private_key="$nfs_server_ssh_key" \
  --ssh_user="$nfs_server_ssh_user" \
  --export_path="$export_path" \
  --run_id="$run_id" \
  --expected_tasks="$ready_node_count"

log_info "Docker Swarm NFSv4.1 test passed across all ${ready_node_count} node(s)."

trap - EXIT
"${NFS_TEST_DIR}/cleanup-nfs-test.sh" \
  --host="$host" \
  --ssh_private_key="$ssh_key" \
  --ssh_user="$ssh_user" \
  --nfs_server_host="$nfs_server_host" \
  --nfs_server_ssh_private_key="$nfs_server_ssh_key" \
  --nfs_server_ssh_user="$nfs_server_ssh_user" \
  --export_path="$export_path" \
  --service="$service_name" \
  --config="$config_name" \
  --run_id="$run_id"

echo OK
