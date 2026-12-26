#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Installs nfs-common on an NFS client node (if missing) and verifies
# /sbin/mount.nfs is available for Docker's local NFS volume driver.
#
# Example usage:
#   ./scripts/subs/nfs/install-nfs-client.sh \
#     --host=<node-public-ip> \
#     --ssh_private_key=.ssh/id_ed25519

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
# shellcheck source=../../shared/remote_sudo_prefix.sh
source "${SHARED_DIR}/remote_sudo_prefix.sh"
# shellcheck source=../../shared/run_remote_command.sh
source "${SHARED_DIR}/run_remote_command.sh"

host=""
ssh_key=""
ssh_user="$DEFAULT_SSH_USER"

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

sudo_prefix="$(remote_sudo_prefix "$ssh_user")"

if run_remote_command "$ssh_key" "$ssh_user" "$host" "dpkg -s '${NFS_CLIENT_PACKAGE}' >/dev/null 2>&1"; then
  log_info "${NFS_CLIENT_PACKAGE} is already installed on ${host}."
else
  log_info "Installing ${NFS_CLIENT_PACKAGE} on ${host}..."
  run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "${sudo_prefix:+$sudo_prefix }apt-get update -qq && DEBIAN_FRONTEND=noninteractive ${sudo_prefix:+$sudo_prefix }apt-get install -y -qq '${NFS_CLIENT_PACKAGE}'"
fi

if ! run_remote_command "$ssh_key" "$ssh_user" "$host" "test -x /sbin/mount.nfs"; then
  log_error "/sbin/mount.nfs not found on ${host} after installing ${NFS_CLIENT_PACKAGE}."
  exit 1
fi

log_info "NFS client ready on ${host}."
