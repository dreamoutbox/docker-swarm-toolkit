#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Adds NFSv4.1 (2049/tcp) UFW allow rules on the NFS server ONLY if UFW is
# already active. Never force-enables UFW so cloud firewall setups are not disrupted.
#
# Example usage:
#   ./scripts/subs/nfs/configure-ufw.sh \
#     --host=<nfs-server-public-ip> \
#     --server_private_ip=<nfs-server-private-ip> \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --client_ips=<node-1-private-ip>,<node-2-private-ip>,<node-3-private-ip>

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
server_private_ip=""
ssh_key=""
ssh_user="$DEFAULT_SSH_USER"
client_ips=""
allowed_cidr=""
vpc_interface=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host=*)
      host="${1#*=}"
      ;;
    --server_private_ip=*)
      server_private_ip="${1#*=}"
      ;;
    --ssh_private_key=*)
      ssh_key="${1#*=}"
      ;;
    --ssh_user=*)
      ssh_user="${1#*=}"
      ;;
    --client_ips=*)
      client_ips="${1#*=}"
      ;;
    --allowed_cidr=*)
      allowed_cidr="${1#*=}"
      ;;
    --vpc_interface=*)
      vpc_interface="${1#*=}"
      ;;
    *)
      log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
  shift
done

if [[ -z "$host" || -z "$server_private_ip" ]]; then
  log_error "--host and --server_private_ip are required."
  exit 1
fi
validate_file_exists "$ssh_key" "SSH private key"

if [[ -z "$allowed_cidr" && -z "$client_ips" ]]; then
  log_error "Either --client_ips or --allowed_cidr is required."
  exit 1
fi

sudo_prefix="$(remote_sudo_prefix "$ssh_user")"

if ! run_remote_command "$ssh_key" "$ssh_user" "$host" "command -v ufw >/dev/null 2>&1"; then
  log_info "UFW is not installed on ${host}. Skipping host firewall rules (ensure cloud firewall allows ${NFS_PORT}/tcp between VPC nodes)."
  exit 0
fi

ufw_status="$(run_remote_command "$ssh_key" "$ssh_user" "$host" "${sudo_prefix:+$sudo_prefix }ufw status" || true)"
if ! grep -q '^Status: active' <<< "$ufw_status"; then
  log_info "UFW is inactive on ${host}. Skipping host firewall rules (ensure cloud firewall allows ${NFS_PORT}/tcp between VPC nodes)."
  exit 0
fi

if [[ -z "$vpc_interface" ]]; then
  vpc_interface="$(run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "ip -o addr show to '${server_private_ip}'" | awk '{print $2; exit}')"
fi

if [[ -z "$vpc_interface" ]]; then
  log_error "Could not detect VPC network interface for ${server_private_ip} on ${host}. Pass --vpc_interface=<iface>."
  exit 1
fi

allowed_sources=()
if [[ -n "$allowed_cidr" ]]; then
  allowed_sources+=("$allowed_cidr")
else
  IFS=',' read -r -a allowed_sources <<< "$client_ips"
fi

log_info "UFW is active on ${host}. Allowing NFSv4.1 (${NFS_PORT}/tcp) on interface '${vpc_interface}'..."
for source_addr in "${allowed_sources[@]}"; do
  [[ -z "$source_addr" ]] && continue
  run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "${sudo_prefix:+$sudo_prefix }ufw allow in on '${vpc_interface}' from '${source_addr}' to any port '${NFS_PORT}' proto tcp >/dev/null"
done

log_info "UFW NFS rules applied on ${host}."
