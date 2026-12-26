#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Runs ansible/playbooks/setup-docker-swarm.yml using ansible/inventory.ini
# (copied from ansible/inventory.example.ini).
#
# Example usage:
#   ./ansible/setup-docker-swarm-ansible.sh
#   ./ansible/setup-docker-swarm-ansible.sh --check --diff
#   ./ansible/setup-docker-swarm-ansible.sh --inventory=ansible/inventory.ini

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SHARED_DIR="${REPO_ROOT}/scripts/shared"
PLAYBOOK="${SCRIPT_DIR}/playbooks/setup-docker-swarm.yml"

# shellcheck source=../scripts/shared/constants.sh
source "${SHARED_DIR}/constants.sh"
# shellcheck source=../scripts/shared/log_info.sh
source "${SHARED_DIR}/log_info.sh"
# shellcheck source=../scripts/shared/log_error.sh
source "${SHARED_DIR}/log_error.sh"
# shellcheck source=../scripts/shared/validate_file_exists.sh
source "${SHARED_DIR}/validate_file_exists.sh"
# shellcheck source=../scripts/shared/validate_ansible_inventory.sh
source "${SHARED_DIR}/validate_ansible_inventory.sh"
# shellcheck source=../scripts/shared/ensure_local_bin_path.sh
source "${SHARED_DIR}/ensure_local_bin_path.sh"
# shellcheck source=../scripts/shared/ensure_ansible_playbook.sh
source "${SHARED_DIR}/ensure_ansible_playbook.sh"

inventory_file="${REPO_ROOT}/${DEFAULT_ANSIBLE_INVENTORY}"
ansible_extra_flags=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      cat <<'EOF'
Usage: ./ansible/setup-docker-swarm-ansible.sh [OPTIONS]

Options:
  --inventory=<path>   Ansible inventory file (default: ansible/inventory.ini)
  --check              Pass --check (dry-run) to ansible-playbook
  --diff               Pass --diff to ansible-playbook
EOF
      exit 0
      ;;
    --inventory=*) inventory_file="${1#*=}" ;;
    --check|--diff) ansible_extra_flags+=("$1") ;;
    *)
      log_error "Unknown option: $1"
      exit 1
      ;;
  esac
  shift
done

ensure_ansible_playbook
validate_file_exists "$PLAYBOOK" "Ansible playbook"
validate_ansible_inventory "$inventory_file"

resolved_inventory="$(cd "$(dirname "$inventory_file")" && pwd)/$(basename "$inventory_file")"

log_info "Running Ansible Docker Swarm setup with inventory '${inventory_file}'..."
(
  cd "$REPO_ROOT"
  ANSIBLE_CONFIG="${REPO_ROOT}/ansible.cfg" \
    ansible-playbook -i "$resolved_inventory" "${ansible_extra_flags[@]}" "$PLAYBOOK"
)

echo OK
