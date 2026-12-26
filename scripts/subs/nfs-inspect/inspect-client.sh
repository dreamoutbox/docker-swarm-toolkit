#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Inspects NFS client readiness and configuration on a remote node:
#   - nfs-common package and /sbin/mount.nfs availability
#   - TCP connectivity to the NFS server's private IP on port 2049
#   - Active NFS mounts (findmnt)
#   - Existing Docker local volumes configured with type=nfs
#
# Example usage:
#   ./scripts/subs/nfs-inspect/inspect-client.sh \
#     --host=<node-public-ip> \
#     --server_private_ip=<nfs-server-private-ip> \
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
server_private_ip=""
ssh_key=""
ssh_user="$DEFAULT_SSH_USER"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host=*)
      host="${1#*=}"
      ;;
    --server_private_ip=*)
      server_private_ip="${1#*=}"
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

if [[ -z "$host" || -z "$server_private_ip" ]]; then
  log_error "--host and --server_private_ip are required."
  exit 1
fi
validate_file_exists "$ssh_key" "SSH private key"

sudo_prefix="$(remote_sudo_prefix "$ssh_user")"
failures=0

log_info "=== NFS Client Inspection: ${host} ==="

if run_remote_command "$ssh_key" "$ssh_user" "$host" "dpkg -s '${NFS_CLIENT_PACKAGE}' >/dev/null 2>&1 && test -x /sbin/mount.nfs"; then
  log_info "[OK] ${NFS_CLIENT_PACKAGE} installed and /sbin/mount.nfs present"
else
  log_error "[FAIL] ${NFS_CLIENT_PACKAGE} or /sbin/mount.nfs missing on ${host}"
  failures=$((failures + 1))
fi

if run_remote_command "$ssh_key" "$ssh_user" "$host" "timeout '${SMOKE_HTTP_TIMEOUT}' bash -c 'exec 3<>/dev/tcp/${server_private_ip}/${NFS_PORT}' 2>/dev/null"; then
  log_info "[OK] TCP connectivity to ${server_private_ip}:${NFS_PORT} succeeded"
else
  log_error "[FAIL] Cannot reach NFS server at ${server_private_ip}:${NFS_PORT} from ${host}"
  failures=$((failures + 1))
fi

nfs_mounts="$(run_remote_command "$ssh_key" "$ssh_user" "$host" "findmnt -t nfs,nfs4 -o TARGET,SOURCE,FSTYPE,OPTIONS 2>/dev/null || true")"
if [[ -n "$nfs_mounts" ]]; then
  log_info "[INFO] Active NFS mounts:"
  printf '%s\n' "$nfs_mounts"
else
  log_info "[INFO] Active NFS mounts: (none)"
fi

docker_nfs_volumes="$(run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "command -v docker >/dev/null 2>&1 && ${sudo_prefix:+$sudo_prefix }docker volume ls --filter 'driver=local' --format '{{.Name}}' || true")"

if [[ -n "$docker_nfs_volumes" ]]; then
  log_info "[INFO] Local Docker volumes present on ${host}:"
  printf '%s\n' "$docker_nfs_volumes"
fi

if (( failures > 0 )); then
  log_error "NFS client inspection on ${host} failed with ${failures} issue(s)."
  exit 1
fi

log_info "NFS client inspection passed on ${host}."
