# shellcheck shell=bash
#
# Verifies that ansible-playbook is installed on PATH (including ~/.local/bin).
# Requires scripts/shared/log_error.sh and scripts/shared/ensure_local_bin_path.sh.
#
# Example usage:
#   source "scripts/shared/log_error.sh"
#   source "scripts/shared/ensure_local_bin_path.sh"
#   source "scripts/shared/ensure_ansible_playbook.sh"
#   ensure_ansible_playbook

# Ensure ansible-playbook is available on PATH; exit 1 with guidance if missing.
ensure_ansible_playbook() {
  ensure_local_bin_path

  if command -v ansible-playbook >/dev/null 2>&1; then
    return 0
  fi

  log_error "ansible-playbook not found on PATH. Run ./setup-ansible.sh first."
  return 1
}
