#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Checks whether Docker is installed on a remote host and installs it via the
# official Docker convenience script (https://get.docker.com) if missing.
#
# Example usage:
#   ./scripts/subs/docker-swarm/install-docker.sh \
#     --host=<node-1-public-ip> \
#     --ssh_private_key=.ssh/id_ed25519
#
#   ./scripts/subs/docker-swarm/install-docker.sh \
#     --host=<node-1-public-ip> \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --ssh_user=ubuntu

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

sudo_prefix="$(remote_sudo_prefix "$ssh_user")"

if run_remote_command "$ssh_key" "$ssh_user" "$host" "command -v docker >/dev/null 2>&1"; then
  log_info "Docker is already installed on ${host}."
else
  log_info "Docker not found on ${host}. Installing via ${DOCKER_INSTALL_URL}..."

  if ! run_remote_command "$ssh_key" "$ssh_user" "$host" "command -v curl >/dev/null 2>&1"; then
    log_error "curl is required on ${host} to install Docker."
    exit 1
  fi

  run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "curl -fsSL '${DOCKER_INSTALL_URL}' | ${sudo_prefix:+$sudo_prefix }sh"

  run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "command -v systemctl >/dev/null 2>&1 && ${sudo_prefix:+$sudo_prefix }systemctl enable --now docker || true"
fi

docker_version="$(run_remote_command "$ssh_key" "$ssh_user" "$host" "${sudo_prefix:+$sudo_prefix }docker --version")"
log_info "Docker ready on ${host}: ${docker_version}"
