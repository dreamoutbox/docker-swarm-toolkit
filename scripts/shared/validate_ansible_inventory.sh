# shellcheck shell=bash
#
# Validates that an Ansible inventory file exists and is readable, printing a
# setup hint pointing to ansible/inventory.example.ini when missing.
# Requires scripts/shared/log_error.sh.
#
# Example usage:
#   source "scripts/shared/log_error.sh"
#   source "scripts/shared/validate_ansible_inventory.sh"
#   validate_ansible_inventory "ansible/inventory.ini"

# Return 0 if inventory file exists and is readable; otherwise log hint and return 1.
# Params:
#   $1 - inventory_path: Path to Ansible inventory file.
validate_ansible_inventory() {
  local inventory_path="$1"

  if [[ -n "$inventory_path" && -f "$inventory_path" && -r "$inventory_path" ]]; then
    return 0
  fi

  log_error "Inventory file not found or not readable: ${inventory_path}"
  log_error "Create it from the template: cp ansible/inventory.example.ini ansible/inventory.ini"
  return 1
}
