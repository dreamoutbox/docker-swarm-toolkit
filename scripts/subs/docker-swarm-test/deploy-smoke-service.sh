#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Creates a temporary attachable overlay network, deploys a global smoke-test
# service across all Swarm nodes, and waits until every Ready node runs a task.
#
# Example usage:
#   ./scripts/subs/docker-swarm-test/deploy-smoke-service.sh \
#     --host=<manager-public-ip> \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --network=swarm-smoke-net \
#     --service=swarm-smoke-svc \
#     --expected_tasks=3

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

host=""
ssh_key=""
ssh_user="$DEFAULT_SSH_USER"
network_name=""
service_name=""
expected_tasks=""
image="$DEFAULT_SMOKE_IMAGE"
timeout_seconds="$DEFAULT_SMOKE_TIMEOUT"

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
    --network=*)
      network_name="${1#*=}"
      ;;
    --service=*)
      service_name="${1#*=}"
      ;;
    --expected_tasks=*)
      expected_tasks="${1#*=}"
      ;;
    --image=*)
      image="${1#*=}"
      ;;
    --timeout=*)
      timeout_seconds="${1#*=}"
      ;;
    *)
      log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
  shift
done

if [[ -z "$host" || -z "$network_name" || -z "$service_name" || -z "$expected_tasks" ]]; then
  log_error "--host, --network, --service, and --expected_tasks are required."
  exit 1
fi
validate_file_exists "$ssh_key" "SSH private key"

sudo_prefix="$(remote_sudo_prefix "$ssh_user")"

log_info "Creating overlay network '${network_name}' on ${host}..."
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }docker network create --driver overlay --attachable '${network_name}' >/dev/null"

log_info "Deploying global smoke service '${service_name}' (${image}) across ${expected_tasks} node(s)..."
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }docker service create --detach --name '${service_name}' --mode global --network '${network_name}' '${image}' >/dev/null"

elapsed=0
while (( elapsed <= timeout_seconds )); do
  running_count="$(run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "${sudo_prefix:+$sudo_prefix }docker service ps --filter 'desired-state=running' --format '{{.CurrentState}}' '${service_name}'" \
    | grep -c "^${TASK_STATE_RUNNING}" || true)"

  if (( running_count >= expected_tasks )); then
    log_info "Smoke service '${service_name}' converged: ${running_count}/${expected_tasks} task(s) Running."
    exit 0
  fi

  sleep "$SMOKE_POLL_INTERVAL"
  elapsed=$((elapsed + SMOKE_POLL_INTERVAL))
done

log_error "Timed out after ${timeout_seconds}s waiting for ${expected_tasks} Running task(s) on '${service_name}' (last count: ${running_count:-0})."
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }docker service ps --no-trunc '${service_name}'" >&2 || true
exit 1
