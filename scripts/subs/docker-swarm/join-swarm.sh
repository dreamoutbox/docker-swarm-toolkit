#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Joins a remote node to an existing Docker Swarm using the manager's private IP,
# join token, and this node's private IP as advertise address. Skips if already active.
#
# Example usage:
#   ./scripts/subs/docker-swarm/join-swarm.sh \
#     --host=<node-2-public-ip> \
#     --private_ip=<node-2-private-ip> \
#     --manager_ip=<node-1-private-ip> \
#     --token=<join-token> \
#     --ssh_private_key=.ssh/id_ed25519

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="${SCRIPT_DIR}/../../shared"

# shellcheck source=../../shared/constants.sh
source "${SHARED_DIR}/constants.sh"
# shellcheck source=../../shared/log_info.sh
source "${SHARED_DIR}/log_info.sh"
# shellcheck source=../../shared/log_error.sh
source "${SHARED_DIR}/log_error.sh"
# shellcheck source=../../shared/validate_file_exists.sh
source "${SHARED_DIR}/validate_file_exists.sh"
# shellcheck source=../../shared/remote_sudo_prefix.sh
source "${SHARED_DIR}/remote_sudo_prefix.sh"
# shellcheck source=../../shared/run_remote_command.sh
source "${SHARED_DIR}/run_remote_command.sh"
# shellcheck source=../../shared/get_swarm_state.sh
source "${SHARED_DIR}/get_swarm_state.sh"

host=""
private_ip=""
manager_ip=""
token=""
ssh_key=""
ssh_user="$DEFAULT_SSH_USER"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host=*)
      host="${1#*=}"
      ;;
    --private_ip=*)
      private_ip="${1#*=}"
      ;;
    --manager_ip=*)
      manager_ip="${1#*=}"
      ;;
    --token=*)
      token="${1#*=}"
      ;;
    --ssh_private_key=*)
      ssh_key="${1#*=}"
      ;;
    --ssh_user=*)
      ssh_user="${1#*=}"
      ;;
    *)
      log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
  shift
done

if [[ -z "$host" || -z "$private_ip" || -z "$manager_ip" || -z "$token" ]]; then
  log_error "--host, --private_ip, --manager_ip, and --token are required."
  exit 1
fi
validate_file_exists "$ssh_key" "SSH private key"

swarm_state="$(get_swarm_state "$ssh_key" "$ssh_user" "$host")"
if [[ "$swarm_state" == "$SWARM_STATE_ACTIVE" ]]; then
  log_info "Node ${host} is already in an active Docker Swarm. Skipping join."
  exit 0
fi

sudo_prefix="$(remote_sudo_prefix "$ssh_user")"
log_info "Joining ${host} (advertise-addr: ${private_ip}) to swarm manager ${manager_ip}:${SWARM_PORT}..."
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }docker swarm join --token '${token}' --advertise-addr '${private_ip}' '${manager_ip}:${SWARM_PORT}'"

log_info "Node ${host} joined the Docker Swarm."
