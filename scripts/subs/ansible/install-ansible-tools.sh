#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Installs ansible-core and ansible-lint globally into ~/.local/bin using
# `uv tool install`, making ansible, ansible-playbook, ansible-galaxy, and
# ansible-lint usable from any directory.
#
# Example usage:
#   ./scripts/subs/ansible/install-ansible-tools.sh
#   ./scripts/subs/ansible/install-ansible-tools.sh --upgrade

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

upgrade=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      echo "Usage: ./scripts/subs/ansible/install-ansible-tools.sh [--upgrade]"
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

if ! command -v uv >/dev/null 2>&1; then
  log_error "uv is not installed. Run ./scripts/subs/ansible/install-uv.sh first."
  exit 1
fi

if [[ "$upgrade" -eq 1 ]]; then
  log_info "Installing/upgrading ${ANSIBLE_CORE_PACKAGE} via uv tool..."
  uv tool install --upgrade "$ANSIBLE_CORE_PACKAGE"
  log_info "Installing/upgrading ${ANSIBLE_LINT_PACKAGE} via uv tool..."
  uv tool install --upgrade "$ANSIBLE_LINT_PACKAGE"
else
  if command -v ansible-playbook >/dev/null 2>&1; then
    log_info "${ANSIBLE_CORE_PACKAGE} is already installed: $(ansible-playbook --version | head -n 1)"
  else
    log_info "Installing ${ANSIBLE_CORE_PACKAGE} globally via uv tool..."
    uv tool install "$ANSIBLE_CORE_PACKAGE"
  fi

  if command -v ansible-lint >/dev/null 2>&1; then
    log_info "${ANSIBLE_LINT_PACKAGE} is already installed: $(ansible-lint --version | head -n 1)"
  else
    log_info "Installing ${ANSIBLE_LINT_PACKAGE} globally via uv tool..."
    uv tool install "$ANSIBLE_LINT_PACKAGE"
  fi
fi

log_info "Global Ansible CLI tools ready in ~/.local/bin."
