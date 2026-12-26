#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Cleans up the temporary smoke-test service and overlay network created during
# Docker Swarm health testing. Retries network removal while endpoints detach.
#
# Example usage:
#   ./scripts/subs/docker-swarm-test/cleanup-smoke-service.sh \
#     --host=<manager-public-ip> \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --network=swarm-smoke-net \
#     --service=swarm-smoke-svc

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
    *)
      log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
  shift
done

if [[ -z "$host" || -z "$network_name" || -z "$service_name" ]]; then
  log_error "--host, --network, and --service are required."
  exit 1
fi
validate_file_exists "$ssh_key" "SSH private key"

sudo_prefix="$(remote_sudo_prefix "$ssh_user")"

log_info "Removing smoke service '${service_name}'..."
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }docker service rm '${service_name}' >/dev/null 2>&1 || true"

attempt=1
while (( attempt <= SMOKE_CLEANUP_RETRIES )); do
  if run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "${sudo_prefix:+$sudo_prefix }docker network rm '${network_name}' >/dev/null 2>&1"; then
    log_info "Removed overlay network '${network_name}'."
    exit 0
  fi

  if ! run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "${sudo_prefix:+$sudo_prefix }docker network inspect '${network_name}' >/dev/null 2>&1"; then
    log_info "Overlay network '${network_name}' already removed."
    exit 0
  fi

  sleep "$SMOKE_CLEANUP_RETRY_DELAY"
  attempt=$((attempt + 1))
done

log_error "Failed to remove overlay network '${network_name}' after ${SMOKE_CLEANUP_RETRIES} attempts."
exit 1
