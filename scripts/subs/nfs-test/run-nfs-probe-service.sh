#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Uploads container-probe.sh as a temporary Docker Swarm config, deploys a
# global NFS-mounted probe service across all Swarm nodes, and waits for every
# node task to complete successfully.
#
# Example usage:
#   ./scripts/subs/nfs-test/run-nfs-probe-service.sh \
#     --host=<manager-public-ip> \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --nfs_server_private_ip=<nfs-server-private-ip> \
#     --export_path=/srv/nfs/docker-data \
#     --service=nfs-test-svc-123 \
#     --config=nfs-test-cfg-123 \
#     --run_id=nfs-test-123 \
#     --expected_tasks=3

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="${SCRIPT_DIR}/../../shared"
PROBE_SCRIPT="${SCRIPT_DIR}/container-probe.sh"

# shellcheck source=../../shared/constants.sh
source "${SHARED_DIR}/constants.sh"
# shellcheck source=../../shared/log_info.sh
source "${SHARED_DIR}/log_info.sh"
# shellcheck source=../../shared/log_error.sh
source "${SHARED_DIR}/log_error.sh"
# shellcheck source=../../shared/validate_file_exists.sh
source "${SHARED_DIR}/validate_file_exists.sh"
# shellcheck source=../../shared/validate_abs_path.sh
source "${SHARED_DIR}/validate_abs_path.sh"
# shellcheck source=../../shared/validate_positive_int.sh
source "${SHARED_DIR}/validate_positive_int.sh"
# shellcheck source=../../shared/remote_sudo_prefix.sh
source "${SHARED_DIR}/remote_sudo_prefix.sh"
# shellcheck source=../../shared/run_remote_command.sh
source "${SHARED_DIR}/run_remote_command.sh"
# shellcheck source=../../shared/build_nfs_mount_spec.sh
source "${SHARED_DIR}/build_nfs_mount_spec.sh"

host=""
ssh_key=""
ssh_user="$DEFAULT_SSH_USER"
nfs_server_private_ip=""
export_path="$DEFAULT_NFS_EXPORT_PATH"
service_name=""
config_name=""
run_id=""
expected_tasks=""
image="$NFS_TEST_IMAGE"
timeout_seconds="$DEFAULT_SMOKE_TIMEOUT"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host=*) host="${1#*=}" ;;
    --ssh_private_key=*) ssh_key="${1#*=}" ;;
    --ssh_user=*) ssh_user="${1#*=}" ;;
    --nfs_server_private_ip=*) nfs_server_private_ip="${1#*=}" ;;
    --export_path=*) export_path="${1#*=}" ;;
    --service=*) service_name="${1#*=}" ;;
    --config=*) config_name="${1#*=}" ;;
    --run_id=*) run_id="${1#*=}" ;;
    --expected_tasks=*) expected_tasks="${1#*=}" ;;
    --image=*) image="${1#*=}" ;;
    --timeout=*) timeout_seconds="${1#*=}" ;;
    *)
      log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
  shift
done

if [[ -z "$host" || -z "$nfs_server_private_ip" || -z "$service_name" || -z "$config_name" || -z "$run_id" ]]; then
  log_error "--host, --nfs_server_private_ip, --service, --config, and --run_id are required."
  exit 1
fi
validate_file_exists "$ssh_key" "SSH private key"
validate_file_exists "$PROBE_SCRIPT" "Container probe script"
validate_abs_path "$export_path" "--export_path"
validate_positive_int "$expected_tasks" "--expected_tasks"
validate_positive_int "$timeout_seconds" "--timeout"

sudo_prefix="$(remote_sudo_prefix "$ssh_user")"

log_info "Creating Swarm config '${config_name}' for NFS probe..."
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }docker config create '${config_name}' - >/dev/null" \
  < "$PROBE_SCRIPT"

mount_spec="$(build_nfs_mount_spec "$nfs_server_private_ip" "$export_path" "$NFS_TEST_MOUNT_PATH")"

log_info "Deploying global NFS probe service '${service_name}' across ${expected_tasks} node(s)..."
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }docker service create --detach --name '${service_name}' --mode global --restart-condition none --hostname '{{.Node.Hostname}}' --config 'source=${config_name},target=/usr/local/bin/probe.sh,mode=0555' --mount '${mount_spec}' -e 'NFS_MOUNT_PATH=${NFS_TEST_MOUNT_PATH}' -e 'RUN_ID=${run_id}' -e 'EXPECTED_TASKS=${expected_tasks}' -e 'TIMEOUT_SECONDS=${timeout_seconds}' '${image}' /usr/local/bin/probe.sh >/dev/null"

elapsed=0
while (( elapsed <= timeout_seconds )); do
  task_states="$(run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "${sudo_prefix:+$sudo_prefix }docker service ps --format '{{.CurrentState}}' '${service_name}'")"

  failed_count="$(grep -c "^${TASK_STATE_FAILED}" <<< "$task_states" || true)"
  if (( failed_count > 0 )); then
    log_error "NFS probe failed on ${failed_count} task(s):"
    run_remote_command "$ssh_key" "$ssh_user" "$host" "${sudo_prefix:+$sudo_prefix }docker service ps --no-trunc '${service_name}'" >&2 || true
    run_remote_command "$ssh_key" "$ssh_user" "$host" "${sudo_prefix:+$sudo_prefix }docker service logs '${service_name}'" >&2 || true
    exit 1
  fi

  complete_count="$(grep -c "^${TASK_STATE_COMPLETE}" <<< "$task_states" || true)"
  if (( complete_count >= expected_tasks )); then
    log_info "Cross-node NFS mount and read/write passed on all ${complete_count}/${expected_tasks} node(s)."
    exit 0
  fi

  sleep "$SMOKE_POLL_INTERVAL"
  elapsed=$((elapsed + SMOKE_POLL_INTERVAL))
done

log_error "Timed out after ${timeout_seconds}s waiting for ${expected_tasks} Completed NFS probe task(s) (completed: ${complete_count:-0})."
run_remote_command "$ssh_key" "$ssh_user" "$host" "${sudo_prefix:+$sudo_prefix }docker service ps --no-trunc '${service_name}'" >&2 || true
exit 1
