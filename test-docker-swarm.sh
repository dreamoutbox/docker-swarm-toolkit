#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Runs an end-to-end health and smoke test against a Docker Swarm cluster:
#   1. Verifies all nodes are Ready/Active, a Leader is elected, and quorum is healthy.
#   2. Creates a temporary attachable overlay network and deploys a global smoke service.
#   3. Verifies Swarm VIP routing, internal DNS (`tasks.<service>`), and cross-node
#      overlay connectivity to every node's task container.
#   4. Cleans up the temporary service and overlay network (even on failure).
#
# Example usage:
#   ./test-docker-swarm.sh \
#     --host=<manager-public-ip> \
#     --ssh_private_key=.ssh/id_ed25519
#
#   ./test-docker-swarm.sh \
#     --host=<manager-public-ip> \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --expected_nodes=3 \
#     --timeout=90

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="${SCRIPT_DIR}/scripts/shared"
SUBS_DIR="${SCRIPT_DIR}/scripts/subs/docker-swarm-test"

# shellcheck source=scripts/shared/constants.sh
source "${SHARED_DIR}/constants.sh"
# shellcheck source=scripts/shared/log_info.sh
source "${SHARED_DIR}/log_info.sh"
# shellcheck source=scripts/shared/log_error.sh
source "${SHARED_DIR}/log_error.sh"
# shellcheck source=scripts/shared/validate_file_exists.sh
source "${SHARED_DIR}/validate_file_exists.sh"
# shellcheck source=scripts/shared/remote_sudo_prefix.sh
source "${SHARED_DIR}/remote_sudo_prefix.sh"
# shellcheck source=scripts/shared/run_remote_command.sh
source "${SHARED_DIR}/run_remote_command.sh"
# shellcheck source=scripts/shared/get_ready_node_count.sh
source "${SHARED_DIR}/get_ready_node_count.sh"

host=""
ssh_key=""
ssh_user="$DEFAULT_SSH_USER"
expected_nodes="$DEFAULT_EXPECTED_NODES"
timeout_seconds="$DEFAULT_SMOKE_TIMEOUT"
image="$DEFAULT_SMOKE_IMAGE"

while [[ $# -gt 0 ]]; do
  arg="$1"

  if [[ "$arg" == "-h" || "$arg" == "--help" ]]; then
    cat <<'EOF'
Usage: ./test-docker-swarm.sh [OPTIONS]

Options:
  --host=<ip>                Manager public IP used for SSH (required)
  --ssh_private_key=<path>   SSH private key for the manager node (required)
  --ssh_user=<user>          SSH username (default: root)
  --expected_nodes=<N>       Minimum Ready/Active nodes expected (default: 1)
  --timeout=<seconds>        Max wait for smoke service convergence (default: 60)
  --image=<image>            Container image for smoke service (default: nginx:alpine)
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

if [[ -z "$host" ]]; then
  log_error "--host is required."
  exit 1
fi
validate_file_exists "$ssh_key" "SSH private key"

if [[ ! "$expected_nodes" =~ ^[1-9][0-9]*$ ]]; then
  log_error "--expected_nodes must be a positive integer, got '${expected_nodes}'."
  exit 1
fi

if [[ ! "$timeout_seconds" =~ ^[1-9][0-9]*$ ]]; then
  log_error "--timeout must be a positive integer, got '${timeout_seconds}'."
  exit 1
fi

log_info "Starting Docker Swarm smoke test against manager ${host}..."

"${SUBS_DIR}/check-nodes.sh" \
  --host="$host" \
  --ssh_private_key="$ssh_key" \
  --ssh_user="$ssh_user" \
  --expected_nodes="$expected_nodes"

ready_node_count="$(get_ready_node_count "$ssh_key" "$ssh_user" "$host")"
run_id="$(date -u '+%Y%m%d%H%M%S')-$$"
network_name="swarm-smoke-net-${run_id}"
service_name="swarm-smoke-svc-${run_id}"

# Always remove temporary smoke-test resources on exit once deployment begins.
trap '"${SUBS_DIR}/cleanup-smoke-service.sh" --host="$host" --ssh_private_key="$ssh_key" --ssh_user="$ssh_user" --network="$network_name" --service="$service_name" || true' EXIT

"${SUBS_DIR}/deploy-smoke-service.sh" \
  --host="$host" \
  --ssh_private_key="$ssh_key" \
  --ssh_user="$ssh_user" \
  --network="$network_name" \
  --service="$service_name" \
  --expected_tasks="$ready_node_count" \
  --image="$image" \
  --timeout="$timeout_seconds"

"${SUBS_DIR}/check-overlay-routing.sh" \
  --host="$host" \
  --ssh_private_key="$ssh_key" \
  --ssh_user="$ssh_user" \
  --network="$network_name" \
  --service="$service_name" \
  --expected_tasks="$ready_node_count" \
  --image="$image"

log_info "Docker Swarm smoke test passed across ${ready_node_count} node(s)."

trap - EXIT
"${SUBS_DIR}/cleanup-smoke-service.sh" \
  --host="$host" \
  --ssh_private_key="$ssh_key" \
  --ssh_user="$ssh_user" \
  --network="$network_name" \
  --service="$service_name"

echo OK
