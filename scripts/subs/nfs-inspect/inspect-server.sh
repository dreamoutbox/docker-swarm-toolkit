#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Inspects NFS server health and configuration on a remote node:
#   - nfs-kernel-server systemd service state
#   - /etc/nfs.conf version policy (vers3=n, vers4=y, vers4.1=y)
#   - Export directory existence and nobody:nogroup ownership
#   - Active exports (exportfs -v) and root_squash enforcement
#   - TCP port 2049 listening socket
#   - Host UFW firewall status
#
# Example usage:
#   ./scripts/subs/nfs-inspect/inspect-server.sh \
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
failures=0

log_info "=== NFS Server Inspection: ${host} ==="

service_state="$(run_remote_command "$ssh_key" "$ssh_user" "$host" "${sudo_prefix:+$sudo_prefix }systemctl is-active '${NFS_SERVER_SERVICE}'" 2>/dev/null || true)"
if [[ "$service_state" == "active" ]]; then
  log_info "[OK] Service ${NFS_SERVER_SERVICE}: active"
else
  log_error "[FAIL] Service ${NFS_SERVER_SERVICE}: '${service_state:-unknown}' (expected 'active')"
  failures=$((failures + 1))
fi

vers3="$(run_remote_command "$ssh_key" "$ssh_user" "$host" "${sudo_prefix:+$sudo_prefix }nfsconf --get nfsd vers3" 2>/dev/null || true)"
vers4="$(run_remote_command "$ssh_key" "$ssh_user" "$host" "${sudo_prefix:+$sudo_prefix }nfsconf --get nfsd vers4" 2>/dev/null || true)"
vers41="$(run_remote_command "$ssh_key" "$ssh_user" "$host" "${sudo_prefix:+$sudo_prefix }nfsconf --get nfsd vers4.1" 2>/dev/null || true)"

if [[ "$vers3" == "n" && "$vers4" == "y" && "$vers41" == "y" ]]; then
  log_info "[OK] /etc/nfs.conf [nfsd]: vers3=n, vers4=y, vers4.1=y"
else
  log_error "[FAIL] /etc/nfs.conf [nfsd]: vers3='${vers3:-unset}', vers4='${vers4:-unset}', vers4.1='${vers41:-unset}' (expected n/y/y)"
  failures=$((failures + 1))
fi

dir_stat="$(run_remote_command "$ssh_key" "$ssh_user" "$host" "stat -c '%U:%G %a' '${export_path}'" 2>/dev/null || true)"
if [[ "$dir_stat" == "${NFS_EXPORT_OWNER} "* ]]; then
  log_info "[OK] Export directory ${export_path}: ${dir_stat}"
else
  log_error "[FAIL] Export directory ${export_path}: '${dir_stat:-missing}' (expected owner '${NFS_EXPORT_OWNER}')"
  failures=$((failures + 1))
fi

exports_output="$(run_remote_command "$ssh_key" "$ssh_user" "$host" "${sudo_prefix:+$sudo_prefix }exportfs -v" 2>/dev/null || true)"
if grep -Fq -- "$export_path" <<< "$exports_output"; then
  if grep -Fq -- "no_root_squash" <<< "$exports_output"; then
    log_error "[FAIL] Active exports contain 'no_root_squash' (forbidden; must enforce root_squash):"
    printf '%s\n' "$exports_output" >&2
    failures=$((failures + 1))
  else
    log_info "[OK] Active exports for ${export_path} (root_squash enforced):"
    printf '%s\n' "$exports_output"
  fi
else
  log_error "[FAIL] Export path '${export_path}' not found in 'exportfs -v'."
  failures=$((failures + 1))
fi

listen_output="$(run_remote_command "$ssh_key" "$ssh_user" "$host" "ss -tlnH 'sport = :${NFS_PORT}'" 2>/dev/null || true)"
if [[ -n "$listen_output" ]]; then
  log_info "[OK] Port ${NFS_PORT}/tcp listening:"
  printf '%s\n' "$listen_output"
else
  log_error "[FAIL] Port ${NFS_PORT}/tcp is not listening on ${host}."
  failures=$((failures + 1))
fi

ufw_output="$(run_remote_command "$ssh_key" "$ssh_user" "$host" "command -v ufw >/dev/null 2>&1 && ${sudo_prefix:+$sudo_prefix }ufw status || printf 'not installed\n'" 2>/dev/null || true)"
log_info "[INFO] Host UFW status:"
printf '%s\n' "$ufw_output"

if (( failures > 0 )); then
  log_error "NFS server inspection on ${host} failed with ${failures} issue(s)."
  exit 1
fi

log_info "NFS server inspection passed on ${host}."
