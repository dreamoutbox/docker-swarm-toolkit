#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Runs ansible/playbooks/setup-nfs.yml using ansible/inventory.ini.
#
# Example usage:
#   ./ansible/setup-nfs-ansible.sh
#   ./ansible/setup-nfs-ansible.sh --check --diff
#   ./ansible/setup-nfs-ansible.sh --export_path=/srv/nfs/docker-data --allowed_cidr=<vpc-cidr>

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SHARED_DIR="${REPO_ROOT}/scripts/shared"
PLAYBOOK="${SCRIPT_DIR}/playbooks/setup-nfs.yml"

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
allowed_cidr=""
vpc_interface=""
ansible_extra_flags=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      cat <<'EOF'
Usage: ./ansible/setup-nfs-ansible.sh [OPTIONS]

Options:
  --inventory=<path>       Ansible inventory file (default: ansible/inventory.ini)
  --export_path=<path>     NFS export directory (default: /srv/nfs/docker-data)
  --allowed_cidr=<cidr>    Optional VPC CIDR override instead of per-node private IPs
  --vpc_interface=<iface>  Optional VPC interface for UFW (auto-detected if omitted)
  --check                  Pass --check (dry-run) to ansible-playbook
  --diff                   Pass --diff to ansible-playbook
EOF
      exit 0
      ;;
    --inventory=*) inventory_file="${1#*=}" ;;
    --export_path=*) export_path="${1#*=}" ;;
    --allowed_cidr=*) allowed_cidr="${1#*=}" ;;
    --vpc_interface=*) vpc_interface="${1#*=}" ;;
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
validate_abs_path "$export_path" "--export_path"

resolved_inventory="$(cd "$(dirname "$inventory_file")" && pwd)/$(basename "$inventory_file")"

log_info "Running Ansible NFSv4.1 setup with inventory '${inventory_file}'..."
(
  cd "$REPO_ROOT"
  ANSIBLE_CONFIG="${REPO_ROOT}/ansible.cfg" \
    ansible-playbook -i "$resolved_inventory" "${ansible_extra_flags[@]}" \
    -e "nfs_export_path=${export_path}" \
    -e "nfs_allowed_cidr=${allowed_cidr}" \
    -e "nfs_vpc_interface=${vpc_interface}" \
    "$PLAYBOOK"
)

echo OK
