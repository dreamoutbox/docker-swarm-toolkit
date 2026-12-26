#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Checks Docker Swarm node health and manager quorum from a manager node.
# Verifies every node is Ready and Active, a Leader exists, no manager is
# Unreachable, and Ready node count meets --expected_nodes.
#
# Example usage:
#   ./scripts/subs/docker-swarm-test/check-nodes.sh \
#     --host=<manager-public-ip> \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --expected_nodes=3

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
ssh_key=""
ssh_user="$DEFAULT_SSH_USER"
expected_nodes="$DEFAULT_EXPECTED_NODES"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host=*)
      host="${1#*=}"
      ;;
    --ssh_private_key=*)
      ssh_key="${1#*=}"
      ;;
    --ssh_user=*)
      ssh_user="${1#*=}"
      ;;
    --expected_nodes=*)
      expected_nodes="${1#*=}"
      ;;
    *)
      log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
  shift
done

if [[ -z "$host" ]]; then
  log_error "--host is required."
  exit 1
fi
validate_file_exists "$ssh_key" "SSH private key"

if [[ ! "$expected_nodes" =~ ^[1-9][0-9]*$ ]]; then
  log_error "--expected_nodes must be a positive integer, got '${expected_nodes}'."
  exit 1
fi

swarm_state="$(get_swarm_state "$ssh_key" "$ssh_user" "$host")"
if [[ "$swarm_state" != "$SWARM_STATE_ACTIVE" ]]; then
  log_error "Node ${host} is not in an active swarm (state: '${swarm_state}')."
  exit 1
fi

sudo_prefix="$(remote_sudo_prefix "$ssh_user")"
node_rows="$(run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }docker node ls --format '{{.ID}}|{{.Hostname}}|{{.Status}}|{{.Availability}}|{{.ManagerStatus}}'")"

if [[ -z "$node_rows" ]]; then
  log_error "No nodes returned by 'docker node ls' on ${host}."
  exit 1
fi

total_nodes=0
ready_nodes=0
has_leader=0
failures=0

while IFS='|' read -r node_id hostname status availability manager_status; do
  [[ -z "$node_id" ]] && continue
  total_nodes=$((total_nodes + 1))

  if [[ "$status" != "$NODE_STATUS_READY" ]]; then
    log_error "Node ${hostname} (${node_id}) status is '${status}' (expected '${NODE_STATUS_READY}')."
    failures=$((failures + 1))
  else
    ready_nodes=$((ready_nodes + 1))
  fi

  if [[ "$availability" != "$NODE_AVAILABILITY_ACTIVE" ]]; then
    log_error "Node ${hostname} (${node_id}) availability is '${availability}' (expected '${NODE_AVAILABILITY_ACTIVE}')."
    failures=$((failures + 1))
  fi

  if [[ "$manager_status" == "$MANAGER_STATUS_LEADER" ]]; then
    has_leader=1
  elif [[ "$manager_status" == "$MANAGER_STATUS_UNREACHABLE" ]]; then
    log_error "Manager node ${hostname} (${node_id}) is '${MANAGER_STATUS_UNREACHABLE}'."
    failures=$((failures + 1))
  fi
done <<< "$node_rows"

if [[ "$has_leader" -ne 1 ]]; then
  log_error "No Swarm '${MANAGER_STATUS_LEADER}' found in cluster."
  failures=$((failures + 1))
fi

if (( ready_nodes < expected_nodes )); then
  log_error "Found ${ready_nodes} Ready node(s), expected at least ${expected_nodes}."
  failures=$((failures + 1))
fi

if (( failures > 0 )); then
  log_error "Node health check failed with ${failures} issue(s)."
  exit 1
fi

log_info "Node health check passed: ${ready_nodes}/${total_nodes} node(s) Ready and Active, Leader elected."
