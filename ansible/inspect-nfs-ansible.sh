#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Runs ansible/playbooks/inspect-nfs.yml using ansible/inventory.ini.
#
# Example usage:
#   ./ansible/inspect-nfs-ansible.sh
#   ./ansible/inspect-nfs-ansible.sh --export_path=/srv/nfs/docker-data

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SHARED_DIR="${REPO_ROOT}/scripts/shared"
PLAYBOOK="${SCRIPT_DIR}/playbooks/inspect-nfs.yml"

# shellcheck source=../scripts/shared/constants.sh
source "${SHARED_DIR}/constants.sh"
# shellcheck source=../scripts/shared/log_info.sh
source "${SHARED_DIR}/log_info.sh"
# shellcheck source=../scripts/shared/log_error.sh
source "${SHARED_DIR}/log_error.sh"
# shellcheck source=../scripts/shared/validate_file_exists.sh
source "${SHARED_DIR}/validate_file_exists.sh"
# shellcheck source=../scripts/shared/validate_abs_path.sh
source "${SHARED_DIR}/validate_abs_path.sh"
# shellcheck source=../scripts/shared/validate_ansible_inventory.sh
source "${SHARED_DIR}/validate_ansible_inventory.sh"
# shellcheck source=../scripts/shared/ensure_local_bin_path.sh
source "${SHARED_DIR}/ensure_local_bin_path.sh"
# shellcheck source=../scripts/shared/ensure_ansible_playbook.sh
source "${SHARED_DIR}/ensure_ansible_playbook.sh"

inventory_file="${REPO_ROOT}/${DEFAULT_ANSIBLE_INVENTORY}"
export_path="$DEFAULT_NFS_EXPORT_PATH"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      cat <<'EOF'
Usage: ./ansible/inspect-nfs-ansible.sh [OPTIONS]

Options:
  --inventory=<path>    Ansible inventory file (default: ansible/inventory.ini)
  --export_path=<path>  NFS export directory (default: /srv/nfs/docker-data)
EOF
      exit 0
      ;;
    --inventory=*) inventory_file="${1#*=}" ;;
    --export_path=*) export_path="${1#*=}" ;;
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
validate_abs_path "$export_path" "--export_path"

resolved_inventory="$(cd "$(dirname "$inventory_file")" && pwd)/$(basename "$inventory_file")"

log_info "Running Ansible NFS inspection with inventory '${inventory_file}'..."
(
  cd "$REPO_ROOT"
  ANSIBLE_CONFIG="${REPO_ROOT}/ansible.cfg" \
    ansible-playbook -i "$resolved_inventory" \
    -e "nfs_export_path=${export_path}" \
    "$PLAYBOOK"
)

echo OK
