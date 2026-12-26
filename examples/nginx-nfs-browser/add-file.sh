#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Writes a file (either inline text via --content or a local file via
# --local_file) into the shared NFSv4.1 export using a one-shot Docker
# container with the NFS volume mounted.
#
# Example usage:
#   ./examples/nginx-nfs-browser/add-file.sh \
#     --host=<manager-public-ip> \
#     --nfs_server_private_ip=<nfs-server-private-ip> \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --filename=hello.txt \
#     --content="Hello from Docker Swarm NFS"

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
# shellcheck source=../../scripts/shared/remote_sudo_prefix.sh
source "${SHARED_DIR}/remote_sudo_prefix.sh"
# shellcheck source=../../scripts/shared/run_remote_command.sh
source "${SHARED_DIR}/run_remote_command.sh"
# shellcheck source=../../scripts/shared/build_nfs_mount_spec.sh
source "${SHARED_DIR}/build_nfs_mount_spec.sh"

host=""
nfs_server_private_ip=""
ssh_key=""
ssh_user="$DEFAULT_SSH_USER"
export_path="$DEFAULT_NFS_EXPORT_PATH"
filename=""
content=""
local_file=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      cat <<'EOF'
Usage: ./examples/nginx-nfs-browser/add-file.sh [OPTIONS]

Required options:
  --host=<ip>                   Swarm node public IP used for SSH
  --nfs_server_private_ip=<ip>  NFS server VPC private IP
  --ssh_private_key=<path>      SSH private key
  --filename=<name>             Target filename inside the NFS export (e.g. hello.txt)

Content options (choose one; defaults to timestamped message if both omitted):
  --content=<text>              Inline text content to write
  --local_file=<path>           Local file to upload into the NFS export

Optional options:
  --ssh_user=<user>             SSH username (default: root)
  --export_path=<path>          NFS export path (default: /srv/nfs/docker-data)
EOF
      exit 0
      ;;
    --host=*) host="${1#*=}" ;;
    --nfs_server_private_ip=*) nfs_server_private_ip="${1#*=}" ;;
    --ssh_private_key=*) ssh_key="${1#*=}" ;;
    --ssh_user=*) ssh_user="${1#*=}" ;;
    --export_path=*) export_path="${1#*=}" ;;
    --filename=*) filename="${1#*=}" ;;
    --content=*) content="${1#*=}" ;;
    --local_file=*) local_file="${1#*=}" ;;
    *)
      log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
  shift
done

if [[ -z "$host" || -z "$nfs_server_private_ip" || -z "$filename" ]]; then
  log_error "--host, --nfs_server_private_ip, and --filename are required."
  exit 1
fi
validate_file_exists "$ssh_key" "SSH private key"
validate_abs_path "$export_path" "--export_path"

if [[ ! "$filename" =~ ^[A-Za-z0-9._-]+$ || "$filename" == "." || "$filename" == ".." ]]; then
  log_error "Invalid --filename '${filename}'. Use a flat filename with alphanumeric, dot, dash, or underscore characters."
  exit 1
fi

if [[ -n "$content" && -n "$local_file" ]]; then
  log_error "Specify either --content or --local_file, not both."
  exit 1
fi

if [[ -n "$local_file" ]]; then
  validate_file_exists "$local_file" "Local upload file"
fi

sudo_prefix="$(remote_sudo_prefix "$ssh_user")"
mount_spec="$(build_nfs_mount_spec "$nfs_server_private_ip" "$export_path" "$NFS_TEST_MOUNT_PATH")"
remote_cmd="${sudo_prefix:+$sudo_prefix }docker run --rm -i --mount '${mount_spec}' '${NFS_TEST_IMAGE}' tee '${NFS_TEST_MOUNT_PATH}/${filename}' >/dev/null"

log_info "Writing '${filename}' to NFS export ${nfs_server_private_ip}:${export_path} via ${host}..."
if [[ -n "$local_file" ]]; then
  run_remote_command "$ssh_key" "$ssh_user" "$host" "$remote_cmd" < "$local_file"
else
  if [[ -z "$content" ]]; then
    content="Created via add-file.sh at $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  fi
  printf '%s\n' "$content" | run_remote_command "$ssh_key" "$ssh_user" "$host" "$remote_cmd"
fi

log_info "File '${filename}' written to NFS export."
echo OK
