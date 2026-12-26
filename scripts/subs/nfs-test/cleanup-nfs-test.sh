#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Cleans up temporary resources created by ./test-nfs.sh:
#   - Swarm probe service and config on the manager node
#   - Temporary marker directory <export_path>/<run_id> on the NFS server node
#
# Example usage:
#   ./scripts/subs/nfs-test/cleanup-nfs-test.sh \
#     --host=<manager-public-ip> \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --nfs_server_host=<nfs-server-public-ip> \
#     --nfs_server_ssh_private_key=.ssh/id_ed25519 \
#     --export_path=/srv/nfs/docker-data \
#     --service=nfs-test-svc-123 \
#     --config=nfs-test-cfg-123 \
#     --run_id=nfs-test-123

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="${SCRIPT_DIR}/../../shared"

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
# shellcheck source=../../shared/remote_sudo_prefix.sh
source "${SHARED_DIR}/remote_sudo_prefix.sh"
# shellcheck source=../../shared/run_remote_command.sh
source "${SHARED_DIR}/run_remote_command.sh"

host=""
ssh_key=""
ssh_user="$DEFAULT_SSH_USER"
nfs_server_host=""
nfs_server_ssh_key=""
nfs_server_ssh_user=""
export_path="$DEFAULT_NFS_EXPORT_PATH"
service_name=""
config_name=""
run_id=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host=*) host="${1#*=}" ;;
    --ssh_private_key=*) ssh_key="${1#*=}" ;;
    --ssh_user=*) ssh_user="${1#*=}" ;;
    --nfs_server_host=*) nfs_server_host="${1#*=}" ;;
    --nfs_server_ssh_private_key=*) nfs_server_ssh_key="${1#*=}" ;;
    --nfs_server_ssh_user=*) nfs_server_ssh_user="${1#*=}" ;;
    --export_path=*) export_path="${1#*=}" ;;
    --service=*) service_name="${1#*=}" ;;
    --config=*) config_name="${1#*=}" ;;
    --run_id=*) run_id="${1#*=}" ;;
    *)
      log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
  shift
done

nfs_server_host="${nfs_server_host:-$host}"
nfs_server_ssh_key="${nfs_server_ssh_key:-$ssh_key}"
nfs_server_ssh_user="${nfs_server_ssh_user:-$ssh_user}"

if [[ -z "$host" || -z "$service_name" || -z "$config_name" || -z "$run_id" ]]; then
  log_error "--host, --service, --config, and --run_id are required."
  exit 1
fi
validate_file_exists "$ssh_key" "Manager SSH private key"
validate_file_exists "$nfs_server_ssh_key" "NFS server SSH private key"
validate_abs_path "$export_path" "--export_path"

if [[ ! "$run_id" =~ ^[A-Za-z0-9_-]+$ ]]; then
  log_error "Refusing to delete unsafe --run_id '${run_id}'."
  exit 1
fi

manager_sudo="$(remote_sudo_prefix "$ssh_user")"
server_sudo="$(remote_sudo_prefix "$nfs_server_ssh_user")"

log_info "Removing NFS probe service '${service_name}'..."
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${manager_sudo:+$manager_sudo }docker service rm '${service_name}' >/dev/null 2>&1 || true"

attempt=1
while (( attempt <= SMOKE_CLEANUP_RETRIES )); do
  if run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "${manager_sudo:+$manager_sudo }docker config rm '${config_name}' >/dev/null 2>&1"; then
    log_info "Removed Swarm config '${config_name}'."
    break
  fi

  if ! run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "${manager_sudo:+$manager_sudo }docker config inspect '${config_name}' >/dev/null 2>&1"; then
    break
  fi

  sleep "$SMOKE_CLEANUP_RETRY_DELAY"
  attempt=$((attempt + 1))
done

log_info "Removing temporary marker directory '${export_path}/${run_id}' on ${nfs_server_host}..."
run_remote_command \
  "$nfs_server_ssh_key" \
  "$nfs_server_ssh_user" \
  "$nfs_server_host" \
  "${server_sudo:+$server_sudo }rm -rf -- '${export_path}/${run_id}'"

log_info "NFS test cleanup completed."
