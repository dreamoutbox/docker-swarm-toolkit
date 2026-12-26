#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Verifies root_squash enforcement on the NFS server by checking that marker
# files written by container root (UID 0) are owned by nobody:nogroup and not
# root:root (0:0) inside <export_path>/<run_id>.
#
# Example usage:
#   ./scripts/subs/nfs-test/verify-root-squash.sh \
#     --host=<nfs-server-public-ip> \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --export_path=/srv/nfs/docker-data \
#     --run_id=nfs-test-123 \
#     --expected_tasks=3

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
# shellcheck source=../../shared/validate_positive_int.sh
source "${SHARED_DIR}/validate_positive_int.sh"
# shellcheck source=../../shared/run_remote_command.sh
source "${SHARED_DIR}/run_remote_command.sh"

host=""
ssh_key=""
ssh_user="$DEFAULT_SSH_USER"
export_path="$DEFAULT_NFS_EXPORT_PATH"
run_id=""
expected_tasks=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host=*) host="${1#*=}" ;;
    --ssh_private_key=*) ssh_key="${1#*=}" ;;
    --ssh_user=*) ssh_user="${1#*=}" ;;
    --export_path=*) export_path="${1#*=}" ;;
    --run_id=*) run_id="${1#*=}" ;;
    --expected_tasks=*) expected_tasks="${1#*=}" ;;
    *)
      log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
  shift
done

if [[ -z "$host" || -z "$run_id" ]]; then
  log_error "--host and --run_id are required."
  exit 1
fi
validate_file_exists "$ssh_key" "SSH private key"
validate_abs_path "$export_path" "--export_path"
validate_positive_int "$expected_tasks" "--expected_tasks"

if [[ ! "$run_id" =~ ^[A-Za-z0-9_-]+$ ]]; then
  log_error "Invalid --run_id '${run_id}'."
  exit 1
fi

expected_owner_ids="$(run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "printf '%s:%s\n' \"\$(id -u nobody)\" \"\$(getent group nogroup | cut -d: -f3)\"")"

marker_stats="$(run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "stat -c '%u:%g %n' '${export_path}/${run_id}'/node-*.txt")"

file_count=0
while read -r owner_ids file_path; do
  [[ -z "$owner_ids" ]] && continue
  file_count=$((file_count + 1))

  if [[ "$owner_ids" == "0:0" ]]; then
    log_error "root_squash VIOLATION: ${file_path} is owned by root (0:0) on ${host}."
    exit 1
  fi

  if [[ -n "$expected_owner_ids" && "$owner_ids" != "$expected_owner_ids" ]]; then
    log_error "Unexpected owner '${owner_ids}' on ${file_path} (expected '${expected_owner_ids}' for ${NFS_EXPORT_OWNER})."
    exit 1
  fi
done <<< "$marker_stats"

if (( file_count < expected_tasks )); then
  log_error "Expected at least ${expected_tasks} marker file(s) on ${host}, found ${file_count}."
  exit 1
fi

log_info "root_squash check passed: all ${file_count} marker file(s) on ${host} owned by ${NFS_EXPORT_OWNER} (${expected_owner_ids})."
