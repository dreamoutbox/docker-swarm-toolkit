#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Installs required Ansible Galaxy collections from ansible/requirements.yml
# into the user-global ~/.ansible/collections directory so they work from any project.
#
# Example usage:
#   ./scripts/subs/ansible/install-collections.sh
#   ./scripts/subs/ansible/install-collections.sh --upgrade

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../.." && pwd)"
SHARED_DIR="${SCRIPT_DIR}/../../shared"

# shellcheck source=../../shared/constants.sh
source "${SHARED_DIR}/constants.sh"
# shellcheck source=../../shared/log_info.sh
source "${SHARED_DIR}/log_info.sh"
# shellcheck source=../../shared/log_error.sh
source "${SHARED_DIR}/log_error.sh"
# shellcheck source=../../shared/validate_file_exists.sh
source "${SHARED_DIR}/validate_file_exists.sh"
# shellcheck source=../../shared/ensure_local_bin_path.sh
source "${SHARED_DIR}/ensure_local_bin_path.sh"

upgrade=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      echo "Usage: ./scripts/subs/ansible/install-collections.sh [--upgrade]"
      exit 0
      ;;
    --upgrade)
      upgrade=1
      ;;
    *)
      log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
  shift
done

ensure_local_bin_path

if ! command -v ansible-galaxy >/dev/null 2>&1; then
  log_error "ansible-galaxy is not installed. Run ./scripts/subs/ansible/install-ansible-tools.sh first."
  exit 1
fi

requirements_path="${REPO_ROOT}/${ANSIBLE_REQUIREMENTS_FILE}"
validate_file_exists "$requirements_path" "Ansible requirements file"

install_args=(collection install -r "$requirements_path")
if [[ "$upgrade" -eq 1 ]]; then
  install_args+=(--force)
fi

log_info "Installing Ansible Galaxy collections from ${ANSIBLE_REQUIREMENTS_FILE}..."
ansible-galaxy "${install_args[@]}"

log_info "Ansible Galaxy collections installed globally in ~/.ansible/collections."
