#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Sets up Ansible globally on the control machine using uv tools:
#   1. Checks for uv and installs it via https://astral.sh/uv/install.sh if missing.
#   2. Installs ansible-core and ansible-lint globally into ~/.local/bin via uv tool.
#   3. Installs required Galaxy collections (community.docker, ansible.posix,
#      community.general) from ansible/requirements.yml into ~/.ansible/collections.
#   4. Verifies ansible, ansible-playbook, ansible-lint, and all collections.
#
# Example usage:
#   ./setup-ansible.sh
#   ./setup-ansible.sh --upgrade

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="${SCRIPT_DIR}/scripts/shared"
SUBS_DIR="${SCRIPT_DIR}/scripts/subs/ansible"

# shellcheck source=scripts/shared/log_info.sh
source "${SHARED_DIR}/log_info.sh"
# shellcheck source=scripts/shared/log_error.sh
source "${SHARED_DIR}/log_error.sh"

upgrade_args=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      cat <<'EOF'
Usage: ./setup-ansible.sh [OPTIONS]

Options:
  --upgrade   Upgrade ansible-core/ansible-lint via uv tool and force-reinstall Galaxy collections
EOF
      exit 0
      ;;
    --upgrade)
      upgrade_args=(--upgrade)
      ;;
    *)
      log_error "Unknown option: $1"
      exit 1
      ;;
  esac
  shift
done

log_info "Starting global Ansible setup..."

"${SUBS_DIR}/install-uv.sh"
"${SUBS_DIR}/install-ansible-tools.sh" "${upgrade_args[@]}"
"${SUBS_DIR}/install-collections.sh" "${upgrade_args[@]}"
"${SUBS_DIR}/verify-ansible.sh"

log_info "Ansible is ready globally. Run commands with: ansible-playbook <playbook.yml>"
echo OK
