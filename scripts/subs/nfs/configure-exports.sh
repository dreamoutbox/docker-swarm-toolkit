#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Writes managed NFS export rules to /etc/exports.d/docker-swarm.exports with
# root_squash and sec=sys, reloads exports, and restarts nfs-kernel-server.
# Scopes access to specific cluster node private IPs or an explicit CIDR.
#
# Example usage:
#   ./scripts/subs/nfs/configure-exports.sh \
#     --host=<nfs-server-public-ip> \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --export_path=/srv/nfs/docker-data \
#     --client_ips=<node-1-private-ip>,<node-2-private-ip>,<node-3-private-ip>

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
export_path="$DEFAULT_NFS_EXPORT_PATH"
client_ips=""
allowed_cidr=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host=*)
      host="${1#*=}"
      ;;
    --ssh_private_key=*)
      ssh_key="${1#*=}"
      ;;
    --ssh_user=*)
      ssh_user="${1#*=}"
      ;;
    --export_path=*)
      export_path="${1#*=}"
      ;;
    --client_ips=*)
      client_ips="${1#*=}"
      ;;
    --allowed_cidr=*)
      allowed_cidr="${1#*=}"
      ;;
    *)
      log_error "Unknown argument: $1"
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
validate_abs_path "$export_path" "--export_path"

if [[ -z "$allowed_cidr" && -z "$client_ips" ]]; then
  log_error "Either --client_ips or --allowed_cidr is required."
  exit 1
fi

export_entries=""
if [[ -n "$allowed_cidr" ]]; then
  export_entries="${allowed_cidr}(${NFS_EXPORT_OPTIONS})"
else
  IFS=',' read -r -a ip_list <<< "$client_ips"
  for ip in "${ip_list[@]}"; do
    [[ -z "$ip" ]] && continue
    export_entries="${export_entries:+${export_entries} }${ip}(${NFS_EXPORT_OPTIONS})"
  done
fi

if [[ -z "$export_entries" ]]; then
  log_error "No valid client IPs or CIDR provided."
  exit 1
fi

export_line="${export_path} ${export_entries}"
sudo_prefix="$(remote_sudo_prefix "$ssh_user")"

log_info "Writing ${NFS_EXPORTS_FILE} on ${host}..."
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }mkdir -p '${NFS_EXPORTS_DIR}' && ${sudo_prefix:+$sudo_prefix }tee '${NFS_EXPORTS_FILE}' >/dev/null" \
  <<< "$export_line"

log_info "Applying exports and restarting ${NFS_SERVER_SERVICE} on ${host}..."
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }exportfs -arv >/dev/null && ${sudo_prefix:+$sudo_prefix }systemctl enable --now '${NFS_SERVER_SERVICE}' && ${sudo_prefix:+$sudo_prefix }systemctl restart '${NFS_SERVER_SERVICE}'"

log_info "NFS exports active on ${host}: ${export_line}"
