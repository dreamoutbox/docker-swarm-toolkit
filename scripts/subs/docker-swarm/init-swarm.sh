#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Initializes Docker Swarm on a manager node using its private IP as the
# advertise address. Skips initialization if the node is already in an active swarm.
#
# Example usage:
#   ./scripts/subs/docker-swarm/init-swarm.sh \
#     --host=<node-1-public-ip> \
#     --private_ip=<node-1-private-ip> \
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

if [[ -z "$host" || -z "$private_ip" ]]; then
  log_error "--host and --private_ip are required."
  exit 1
fi
validate_file_exists "$ssh_key" "SSH private key"

swarm_state="$(get_swarm_state "$ssh_key" "$ssh_user" "$host")"
if [[ "$swarm_state" == "$SWARM_STATE_ACTIVE" ]]; then
  log_info "Node ${host} is already in an active Docker Swarm. Skipping init."
  exit 0
fi

sudo_prefix="$(remote_sudo_prefix "$ssh_user")"
log_info "Initializing Docker Swarm on ${host} (advertise-addr: ${private_ip})..."
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }docker swarm init --advertise-addr '${private_ip}'"

log_info "Docker Swarm initialized on ${host}."
