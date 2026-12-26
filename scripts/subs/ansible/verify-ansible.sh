#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Verifies that global ansible, ansible-playbook, ansible-lint, and all
# required Ansible Galaxy collections are installed and runnable on PATH.
#
# Example usage:
#   ./scripts/subs/ansible/verify-ansible.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="${SCRIPT_DIR}/../../shared"

# shellcheck source=../../shared/constants.sh
source "${SHARED_DIR}/constants.sh"
# shellcheck source=../../shared/log_info.sh
source "${SHARED_DIR}/log_info.sh"
# shellcheck source=../../shared/log_error.sh
source "${SHARED_DIR}/log_error.sh"
# shellcheck source=../../shared/ensure_local_bin_path.sh
source "${SHARED_DIR}/ensure_local_bin_path.sh"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      echo "Usage: ./scripts/subs/ansible/verify-ansible.sh"
      exit 0
      ;;
    *)
      log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
done

ensure_local_bin_path

for required_bin in ansible ansible-playbook ansible-galaxy ansible-lint; do
  if ! command -v "$required_bin" >/dev/null 2>&1; then
    log_error "Required command not found on PATH: ${required_bin}"
    exit 1
  fi
done

log_info "Verified: $(ansible --version | head -n 1)"
log_info "Verified: $(ansible-playbook --version | head -n 1)"
log_info "Verified: $(ansible-lint --version | head -n 1)"

installed_collections="$(ansible-galaxy collection list)"

missing=0
for collection in "${ANSIBLE_REQUIRED_COLLECTIONS[@]}"; do
  if grep -Eq "^${collection}[[:space:]]" <<< "$installed_collections"; then
    log_info "[OK] Collection installed: ${collection}"
  else
    log_error "[FAIL] Required collection missing: ${collection}"
    missing=$((missing + 1))
  fi
done

if (( missing > 0 )); then
  log_error "Ansible verification failed: ${missing} required collection(s) missing."
  exit 1
fi

log_info "Ansible environment verification passed."
