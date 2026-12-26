#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Inspects the deployed nginx-nfs-browser Docker Swarm stack services and task
# placement across cluster nodes.
#
# Example usage:
#   ./examples/nginx-nfs-browser/inspect-stack.sh \
#     --host=<manager-public-ip> \
#     --ssh_private_key=.ssh/id_ed25519

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="${SCRIPT_DIR}/../../scripts/shared"

# shellcheck source=../../scripts/shared/constants.sh
source "${SHARED_DIR}/constants.sh"
# shellcheck source=../../scripts/shared/log_info.sh
source "${SHARED_DIR}/log_info.sh"
# shellcheck source=../../scripts/shared/log_error.sh
source "${SHARED_DIR}/log_error.sh"
# shellcheck source=../../scripts/shared/validate_file_exists.sh
source "${SHARED_DIR}/validate_file_exists.sh"
# shellcheck source=../../scripts/shared/remote_sudo_prefix.sh
source "${SHARED_DIR}/remote_sudo_prefix.sh"
# shellcheck source=../../scripts/shared/run_remote_command.sh
source "${SHARED_DIR}/run_remote_command.sh"
# shellcheck source=constants.sh
source "${SCRIPT_DIR}/constants.sh"

host=""
ssh_key=""
ssh_user="$DEFAULT_SSH_USER"
stack_name="$DEFAULT_EXAMPLE_STACK_NAME"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      cat <<'EOF'
Usage: ./examples/nginx-nfs-browser/inspect-stack.sh [OPTIONS]

Required options:
  --host=<ip>               Swarm manager public IP used for SSH
  --ssh_private_key=<path>  SSH private key for the manager node

Optional options:
  --ssh_user=<user>         SSH username (default: root)
  --stack_name=<name>       Docker stack name (default: nfs-browser)
EOF
      exit 0
      ;;
    --host=*) host="${1#*=}" ;;
    --ssh_private_key=*) ssh_key="${1#*=}" ;;
    --ssh_user=*) ssh_user="${1#*=}" ;;
    --stack_name=*) stack_name="${1#*=}" ;;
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

if [[ ! "$stack_name" =~ ^[A-Za-z0-9_-]+$ ]]; then
  log_error "Invalid --stack_name '${stack_name}'."
  exit 1
fi

sudo_prefix="$(remote_sudo_prefix "$ssh_user")"

log_info "=== Stack Services: ${stack_name} ==="
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }docker stack services '${stack_name}'"

log_info "=== Stack Tasks: ${stack_name} ==="
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "${sudo_prefix:+$sudo_prefix }docker stack ps --no-trunc '${stack_name}'"

echo OK
