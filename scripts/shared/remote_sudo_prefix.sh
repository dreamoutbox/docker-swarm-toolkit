# shellcheck shell=bash
#
# Returns "sudo" for non-root SSH users and an empty string for root.
# Requires scripts/shared/constants.sh to be sourced first.
#
# Example usage:
#   source "scripts/shared/constants.sh"
#   source "scripts/shared/remote_sudo_prefix.sh"
#   sudo_cmd="$(remote_sudo_prefix "ubuntu")"

# Output "sudo" when the SSH user is not root, or empty string for root.
# Params:
#   $1 - ssh_user: Remote SSH username.
remote_sudo_prefix() {
  local ssh_user="$1"

  if [[ "$ssh_user" == "$DEFAULT_SSH_USER" ]]; then
    return 0
  fi

  printf 'sudo\n'
}
