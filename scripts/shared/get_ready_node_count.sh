# shellcheck shell=bash
#
# Counts Ready and Active nodes in a Docker Swarm cluster from a manager node.
# Requires constants.sh, remote_sudo_prefix.sh, and run_remote_command.sh.
#
# Example usage:
#   source "scripts/shared/constants.sh"
#   source "scripts/shared/remote_sudo_prefix.sh"
#   source "scripts/shared/run_remote_command.sh"
#   source "scripts/shared/get_ready_node_count.sh"
#   count="$(get_ready_node_count ".ssh/id_ed25519" "root" "<manager-public-ip>")"

# Output the count of Ready and Active Swarm nodes.
# Params:
#   $1 - ssh_key: Path to SSH private key file.
#   $2 - ssh_user: Remote SSH username.
#   $3 - host: Manager hostname or IP address.
get_ready_node_count() {
  local ssh_key="$1"
  local ssh_user="$2"
  local host="$3"
  local sudo_prefix

  sudo_prefix="$(remote_sudo_prefix "$ssh_user")"
  run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "${sudo_prefix:+$sudo_prefix }docker node ls --format '{{.Status}}|{{.Availability}}'" \
    | grep -c "^${NODE_STATUS_READY}|${NODE_AVAILABILITY_ACTIVE}$" || true
}
