#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Uploads docker-compose.yml and nginx.conf to a Swarm manager and deploys the
# nginx-nfs-browser stack mounting the shared NFSv4.1 export.
#
# Example usage:
#   ./examples/nginx-nfs-browser/deploy.sh \
#     --host=<manager-public-ip> \
#     --nfs_server_private_ip=<nfs-server-private-ip> \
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
# shellcheck source=../../scripts/shared/validate_abs_path.sh
source "${SHARED_DIR}/validate_abs_path.sh"
# shellcheck source=../../scripts/shared/validate_positive_int.sh
source "${SHARED_DIR}/validate_positive_int.sh"
# shellcheck source=../../scripts/shared/remote_sudo_prefix.sh
source "${SHARED_DIR}/remote_sudo_prefix.sh"
# shellcheck source=../../scripts/shared/run_remote_command.sh
source "${SHARED_DIR}/run_remote_command.sh"
# shellcheck source=constants.sh
source "${SCRIPT_DIR}/constants.sh"

host=""
nfs_server_private_ip=""
ssh_key=""
ssh_user="$DEFAULT_SSH_USER"
export_path="$DEFAULT_NFS_EXPORT_PATH"
nginx_port="$DEFAULT_EXAMPLE_NGINX_PORT"
stack_name="$DEFAULT_EXAMPLE_STACK_NAME"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      cat <<'EOF'
Usage: ./examples/nginx-nfs-browser/deploy.sh [OPTIONS]

Required options:
  --host=<ip>                   Swarm manager public IP used for SSH
  --nfs_server_private_ip=<ip>  NFS server VPC private IP
  --ssh_private_key=<path>      SSH private key for the manager node

Optional options:
  --ssh_user=<user>             SSH username (default: root)
  --export_path=<path>          NFS export path (default: /srv/nfs/docker-data)
  --port=<port>                 Published HTTP port (default: 8080)
  --stack_name=<name>           Docker stack name (default: nfs-browser)
EOF
      exit 0
      ;;
    --host=*) host="${1#*=}" ;;
    --nfs_server_private_ip=*) nfs_server_private_ip="${1#*=}" ;;
    --ssh_private_key=*) ssh_key="${1#*=}" ;;
    --ssh_user=*) ssh_user="${1#*=}" ;;
    --export_path=*) export_path="${1#*=}" ;;
    --port=*) nginx_port="${1#*=}" ;;
    --stack_name=*) stack_name="${1#*=}" ;;
    *)
      log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
  shift
done

if [[ -z "$host" || -z "$nfs_server_private_ip" ]]; then
  log_error "--host and --nfs_server_private_ip are required."
  exit 1
fi
validate_file_exists "$ssh_key" "SSH private key"
validate_abs_path "$export_path" "--export_path"
validate_positive_int "$nginx_port" "--port"

if [[ ! "$stack_name" =~ ^[A-Za-z0-9_-]+$ ]]; then
  log_error "Invalid --stack_name '${stack_name}'."
  exit 1
fi

sudo_prefix="$(remote_sudo_prefix "$ssh_user")"
remote_stage_dir="${EXAMPLE_REMOTE_STAGE_PREFIX}${stack_name}"

log_info "Uploading stack files to ${host}:${remote_stage_dir}..."
tar -C "$SCRIPT_DIR" -cf - docker-compose.yml nginx.conf \
  | run_remote_command \
      "$ssh_key" \
      "$ssh_user" \
      "$host" \
      "mkdir -p '${remote_stage_dir}' && tar -C '${remote_stage_dir}' -xf -"

log_info "Deploying Docker Swarm stack '${stack_name}' (NFS: ${nfs_server_private_ip}:${export_path}, port: ${nginx_port})..."
run_remote_command \
  "$ssh_key" \
  "$ssh_user" \
  "$host" \
  "cd '${remote_stage_dir}' && NFS_SERVER_PRIVATE_IP='${nfs_server_private_ip}' NFS_EXPORT_PATH='${export_path}' NGINX_PORT='${nginx_port}' ${sudo_prefix:+$sudo_prefix -E }docker stack deploy -c docker-compose.yml '${stack_name}'"

log_info "Stack '${stack_name}' deployed. Browse NFS directory at: http://${host}:${nginx_port}/"
echo OK
