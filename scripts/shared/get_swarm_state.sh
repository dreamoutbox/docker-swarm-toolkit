# shellcheck shell=bash
#
# Queries a remote node's Docker Swarm local node state (e.g. "active", "inactive").
# Requires constants.sh, remote_sudo_prefix.sh, and run_remote_command.sh.
#
# Example usage:
#   source "scripts/shared/constants.sh"
#   source "scripts/shared/remote_sudo_prefix.sh"
#   source "scripts/shared/run_remote_command.sh"
#   source "scripts/shared/get_swarm_state.sh"
#   state="$(get_swarm_state ".ssh/id_ed25519" "root" "<node-1-public-ip>")"

# Output the remote node's Docker Swarm LocalNodeState.
# Params:
#   $1 - ssh_key: Path to SSH private key file.
#   $2 - ssh_user: Remote SSH username.
#   $3 - host: Remote hostname or IP address.
get_swarm_state() {
  local ssh_key="$1"
  local ssh_user="$2"
  local host="$3"
  local sudo_prefix

  sudo_prefix="$(remote_sudo_prefix "$ssh_user")"
  run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "${sudo_prefix:+$sudo_prefix }docker info --format '{{.Swarm.LocalNodeState}}'"
}
