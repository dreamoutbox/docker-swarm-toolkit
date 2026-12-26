#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Configures /etc/nfs.conf on the NFS server to enforce NFSv4.1 only and
# disable NFSv3 (vers3=n, vers4=y, vers4.1=y under [nfsd]).
#
# Example usage:
#   ./scripts/subs/nfs/configure-nfs-v41.sh \
#     --host=<nfs-server-public-ip> \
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

if ! run_remote_command "$ssh_key" "$ssh_user" "$host" "command -v nfsconf >/dev/null 2>&1"; then
  log_error "nfsconf command not found on ${host}. Ensure ${NFS_SERVER_PACKAGE} is installed."
  exit 1
fi

log_info "Configuring NFSv4.1-only policy in /etc/nfs.conf on ${host}..."
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }nfsconf --set nfsd vers3 n && ${sudo_prefix:+$sudo_prefix }nfsconf --set nfsd vers4 y && ${sudo_prefix:+$sudo_prefix }nfsconf --set nfsd vers4.1 y"

log_info "NFSv4.1-only configuration applied on ${host}."
