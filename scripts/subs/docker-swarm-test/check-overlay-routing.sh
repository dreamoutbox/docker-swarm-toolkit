#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Verifies Swarm overlay DNS, VIP routing, and cross-node VXLAN connectivity by
# probing both the service VIP and every individual task IP returned by
# `tasks.<service>` from a one-shot container attached to the overlay network.
#
# Example usage:
#   ./scripts/subs/docker-swarm-test/check-overlay-routing.sh \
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

log_info "Probing service VIP http://${service_name}:${SMOKE_SERVICE_PORT} over overlay network '${network_name}'..."
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }docker run --rm --network '${network_name}' '${image}' wget -qO /dev/null --timeout='${SMOKE_HTTP_TIMEOUT}' 'http://${service_name}:${SMOKE_SERVICE_PORT}'"

log_info "Resolving individual task IPs via DNS 'tasks.${service_name}'..."
ahosts_output="$(run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }docker run --rm --network '${network_name}' '${image}' getent ahosts 'tasks.${service_name}'")"

mapfile -t task_ips < <(awk '{print $1}' <<< "$ahosts_output" | sort -u)

if (( ${#task_ips[@]} < expected_tasks )); then
  log_error "Expected at least ${expected_tasks} task IP(s) from tasks.${service_name}, got ${#task_ips[@]}."
  exit 1
fi

for task_ip in "${task_ips[@]}"; do
  [[ -z "$task_ip" ]] && continue
  log_info "Probing task endpoint http://${task_ip}:${SMOKE_SERVICE_PORT}..."
  run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "${sudo_prefix:+$sudo_prefix }docker run --rm --network '${network_name}' '${image}' wget -qO /dev/null --timeout='${SMOKE_HTTP_TIMEOUT}' 'http://${task_ip}:${SMOKE_SERVICE_PORT}'"
done

log_info "Overlay routing check passed: VIP and all ${#task_ips[@]} task endpoint(s) reachable."
