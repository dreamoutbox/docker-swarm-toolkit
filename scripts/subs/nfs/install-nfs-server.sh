#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Installs nfs-kernel-server on the NFS server node (if missing), creates the
# export directory, and sets ownership to nobody:nogroup for root_squash access.
#
# Example usage:
#   ./scripts/subs/nfs/install-nfs-server.sh \
#     --host=<nfs-server-public-ip> \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --export_path=/srv/nfs/docker-data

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

sudo_prefix="$(remote_sudo_prefix "$ssh_user")"

if run_remote_command "$ssh_key" "$ssh_user" "$host" "dpkg -s '${NFS_SERVER_PACKAGE}' >/dev/null 2>&1"; then
  log_info "${NFS_SERVER_PACKAGE} is already installed on ${host}."
else
  log_info "Installing ${NFS_SERVER_PACKAGE} on ${host}..."
  run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "${sudo_prefix:+$sudo_prefix }apt-get update -qq && DEBIAN_FRONTEND=noninteractive ${sudo_prefix:+$sudo_prefix }apt-get install -y -qq '${NFS_SERVER_PACKAGE}'"
fi

log_info "Ensuring export directory '${export_path}' (${NFS_EXPORT_OWNER}) on ${host}..."
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }mkdir -p '${export_path}' && ${sudo_prefix:+$sudo_prefix }chown '${NFS_EXPORT_OWNER}' '${export_path}' && ${sudo_prefix:+$sudo_prefix }chmod 0755 '${export_path}'"

log_info "NFS server package and export directory ready on ${host}."
