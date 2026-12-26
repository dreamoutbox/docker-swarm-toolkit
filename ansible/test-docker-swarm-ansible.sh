#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Runs ansible/playbooks/test-docker-swarm.yml using ansible/inventory.ini.
#
# Example usage:
#   ./ansible/test-docker-swarm-ansible.sh
#   ./ansible/test-docker-swarm-ansible.sh --expected_nodes=3 --timeout=90

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SHARED_DIR="${REPO_ROOT}/scripts/shared"
PLAYBOOK="${SCRIPT_DIR}/playbooks/test-docker-swarm.yml"

# shellcheck source=../scripts/shared/constants.sh
source "${SHARED_DIR}/constants.sh"
# shellcheck source=../scripts/shared/log_info.sh
source "${SHARED_DIR}/log_info.sh"
# shellcheck source=../scripts/shared/log_error.sh
source "${SHARED_DIR}/log_error.sh"
# shellcheck source=../scripts/shared/validate_file_exists.sh
source "${SHARED_DIR}/validate_file_exists.sh"
# shellcheck source=../scripts/shared/validate_positive_int.sh
source "${SHARED_DIR}/validate_positive_int.sh"
# shellcheck source=../scripts/shared/validate_ansible_inventory.sh
source "${SHARED_DIR}/validate_ansible_inventory.sh"
# shellcheck source=../scripts/shared/ensure_local_bin_path.sh
source "${SHARED_DIR}/ensure_local_bin_path.sh"
# shellcheck source=../scripts/shared/ensure_ansible_playbook.sh
source "${SHARED_DIR}/ensure_ansible_playbook.sh"

inventory_file="${REPO_ROOT}/${DEFAULT_ANSIBLE_INVENTORY}"
expected_nodes="$DEFAULT_EXPECTED_NODES"
timeout_seconds="$DEFAULT_SMOKE_TIMEOUT"
image="$DEFAULT_SMOKE_IMAGE"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      cat <<'EOF'
Usage: ./ansible/test-docker-swarm-ansible.sh [OPTIONS]

Options:
  --inventory=<path>    Ansible inventory file (default: ansible/inventory.ini)
  --expected_nodes=<N>  Minimum Ready/Active nodes expected (default: 1)
  --timeout=<seconds>   Max wait for smoke service convergence (default: 60)
  --image=<image>       Container image for smoke service (default: nginx:alpine)
EOF
      exit 0
      ;;
    --inventory=*) inventory_file="${1#*=}" ;;
    --expected_nodes=*) expected_nodes="${1#*=}" ;;
    --timeout=*) timeout_seconds="${1#*=}" ;;
    --image=*) image="${1#*=}" ;;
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
validate_positive_int "$expected_nodes" "--expected_nodes"
validate_positive_int "$timeout_seconds" "--timeout"

resolved_inventory="$(cd "$(dirname "$inventory_file")" && pwd)/$(basename "$inventory_file")"

log_info "Running Ansible Docker Swarm smoke test with inventory '${inventory_file}'..."
(
  cd "$REPO_ROOT"
  ANSIBLE_CONFIG="${REPO_ROOT}/ansible.cfg" \
    ansible-playbook -i "$resolved_inventory" \
    -e "expected_nodes=${expected_nodes}" \
    -e "smoke_timeout_seconds=${timeout_seconds}" \
    -e "smoke_image=${image}" \
    "$PLAYBOOK"
)

echo OK
