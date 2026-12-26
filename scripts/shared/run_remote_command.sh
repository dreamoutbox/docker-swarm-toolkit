# shellcheck shell=bash
#
# Executes a command on a remote host over SSH in non-interactive batch mode.
# Requires scripts/shared/constants.sh to be sourced first.
#
# Example usage:
#   source "scripts/shared/constants.sh"
#   source "scripts/shared/run_remote_command.sh"
#   run_remote_command ".ssh/id_ed25519" "root" "<node-1-public-ip>" "docker --version"

# Execute a shell command on a remote host via SSH.
# Params:
#   $1 - ssh_key: Path to SSH private key file.
#   $2 - ssh_user: Remote SSH username.
#   $3 - host: Remote hostname or IP address.
#   $4 - remote_cmd: Command string to execute on the remote host.
run_remote_command() {
  local ssh_key="$1"
  local ssh_user="$2"
  local host="$3"
  local remote_cmd="$4"

  ssh \
    -i "$ssh_key" \
    -o BatchMode=yes \
    -o "ConnectTimeout=${SSH_CONNECT_TIMEOUT}" \
    -o StrictHostKeyChecking=accept-new \
    "${ssh_user}@${host}" \
    "$remote_cmd"
}
