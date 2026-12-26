#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Sets up NFSv4.1 shared storage across a Docker Swarm cluster over SSH:
#   1. Installs nfs-kernel-server and creates export directory on the NFS server node.
#   2. Enforces NFSv4.1-only policy (vers3=n, vers4=y, vers4.1=y) in /etc/nfs.conf.
#   3. Writes root_squash exports scoped to cluster node private IPs (or --allowed_cidr).
#   4. Adds UFW 2049/tcp allow rules on the VPC interface if UFW is already active.
#   5. Installs nfs-common on all cluster nodes for Docker's local NFS volume driver.
#
# Example usage:
#   ./setup-nfs.sh \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --node_1_public_ip=<node-1-public-ip> \
#     --node_1_private_ip=<node-1-private-ip> \
#     --node_2_public_ip=<node-2-public-ip> \
#     --node_2_private_ip=<node-2-private-ip> \
#     --node_3_public_ip=<node-3-public-ip> \
#     --node_3_private_ip=<node-3-private-ip>

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="${SCRIPT_DIR}/scripts/shared"
SUBS_DIR="${SCRIPT_DIR}/scripts/subs/nfs"

# shellcheck source=scripts/shared/constants.sh
source "${SHARED_DIR}/constants.sh"
# shellcheck source=scripts/shared/log_info.sh
source "${SHARED_DIR}/log_info.sh"
# shellcheck source=scripts/shared/log_error.sh
source "${SHARED_DIR}/log_error.sh"
# shellcheck source=scripts/shared/validate_file_exists.sh
source "${SHARED_DIR}/validate_file_exists.sh"
# shellcheck source=scripts/shared/validate_positive_int.sh
source "${SHARED_DIR}/validate_positive_int.sh"
# shellcheck source=scripts/shared/validate_abs_path.sh
source "${SHARED_DIR}/validate_abs_path.sh"
# shellcheck source=scripts/shared/resolve_node_ssh_key.sh
source "${SHARED_DIR}/resolve_node_ssh_key.sh"

default_ssh_key=""
default_ssh_user="$DEFAULT_SSH_USER"
nfs_server_node="$DEFAULT_NFS_SERVER_NODE"
export_path="$DEFAULT_NFS_EXPORT_PATH"
allowed_cidr=""
vpc_interface=""

declare -A node_public_ips=()
declare -A node_private_ips=()
declare -A node_ssh_keys=()
declare -A node_ssh_users=()
declare -A node_ids_seen=()

while [[ $# -gt 0 ]]; do
  arg="$1"

  if [[ "$arg" == "-h" || "$arg" == "--help" ]]; then
    cat <<'EOF'
Usage: ./setup-nfs.sh [OPTIONS]

Global options:
  --ssh_private_key=<path>           Default SSH private key for all nodes
  --ssh_user=<user>                  Default SSH username (default: root)
  --nfs_server_node=<N>              Node index acting as NFS server (default: 1)
  --export_path=<path>               NFS export directory (default: /srv/nfs/docker-data)
  --allowed_cidr=<cidr>              Optional VPC CIDR override instead of per-node private IPs
  --vpc_interface=<iface>            Optional VPC interface for UFW (auto-detected if omitted)

Per-node options (N is a positive integer: 1, 2, 3, ...):
  --node_<N>_public_ip=<ip>          Public IP used for SSH (required)
  --node_<N>_private_ip=<ip>         Private VPC IP used for NFS exports/traffic (required)
  --node_<N>_ssh_private_key=<path>  Optional per-node SSH key (falls back to --ssh_private_key)
  --node_<N>_ssh_user=<user>         Optional per-node SSH user (falls back to --ssh_user)
EOF
    exit 0
  fi

  if [[ "$arg" == --*=* ]]; then
    flag="${arg%%=*}"
    value="${arg#*=}"
  elif [[ "$arg" == --* && $# -ge 2 ]]; then
    flag="$arg"
    value="$2"
    shift
  else
    log_error "Invalid argument: ${arg}"
    exit 1
  fi

  if [[ "$flag" == "--ssh_private_key" ]]; then
    default_ssh_key="$value"
  elif [[ "$flag" == "--ssh_user" ]]; then
    default_ssh_user="$value"
  elif [[ "$flag" == "--nfs_server_node" ]]; then
    nfs_server_node="$value"
  elif [[ "$flag" == "--export_path" ]]; then
    export_path="$value"
  elif [[ "$flag" == "--allowed_cidr" ]]; then
    allowed_cidr="$value"
  elif [[ "$flag" == "--vpc_interface" ]]; then
    vpc_interface="$value"
  elif [[ "$flag" =~ ^--node_([1-9][0-9]*)_(public_ip|private_ip|ssh_private_key|ssh_user)$ ]]; then
    node_id="${BASH_REMATCH[1]}"
    field="${BASH_REMATCH[2]}"
    node_ids_seen["$node_id"]=1

    case "$field" in
      public_ip) node_public_ips["$node_id"]="$value" ;;
      private_ip) node_private_ips["$node_id"]="$value" ;;
      ssh_private_key) node_ssh_keys["$node_id"]="$value" ;;
      ssh_user) node_ssh_users["$node_id"]="$value" ;;
    esac
  else
    log_error "Unknown option: ${flag}"
    exit 1
  fi

  shift
done

validate_positive_int "$nfs_server_node" "--nfs_server_node"
validate_abs_path "$export_path" "--export_path"

if [[ ${#node_ids_seen[@]} -eq 0 ]]; then
  log_error "At least one node must be specified (e.g. --node_1_public_ip=... --node_1_private_ip=...)."
  exit 1
fi

if [[ -z "${node_ids_seen[$nfs_server_node]:-}" ]]; then
  log_error "Configured --nfs_server_node=${nfs_server_node} was not defined in node arguments."
  exit 1
fi

mapfile -t sorted_node_ids < <(printf '%s\n' "${!node_ids_seen[@]}" | sort -n)

all_private_ips=()
for node_id in "${sorted_node_ids[@]}"; do
  if [[ -z "${node_public_ips[$node_id]:-}" ]]; then
    log_error "Missing --node_${node_id}_public_ip."
    exit 1
  fi

  if [[ -z "${node_private_ips[$node_id]:-}" ]]; then
    log_error "Missing --node_${node_id}_private_ip."
    exit 1
  fi

  resolved_key="$(resolve_node_ssh_key "${node_ssh_keys[$node_id]:-}" "$default_ssh_key")"
  validate_file_exists "$resolved_key" "Node ${node_id} SSH private key"
  node_ssh_keys["$node_id"]="$resolved_key"
  node_ssh_users["$node_id"]="${node_ssh_users[$node_id]:-$default_ssh_user}"
  all_private_ips+=("${node_private_ips[$node_id]}")
done

client_ips_csv="$(IFS=','; printf '%s' "${all_private_ips[*]}")"

server_public_ip="${node_public_ips[$nfs_server_node]}"
server_private_ip="${node_private_ips[$nfs_server_node]}"
server_ssh_key="${node_ssh_keys[$nfs_server_node]}"
server_ssh_user="${node_ssh_users[$nfs_server_node]}"

log_info "Setting up NFSv4.1 server on node ${nfs_server_node} (${server_public_ip} / ${server_private_ip})..."

"${SUBS_DIR}/install-nfs-server.sh" \
  --host="$server_public_ip" \
  --ssh_private_key="$server_ssh_key" \
  --ssh_user="$server_ssh_user" \
  --export_path="$export_path"

"${SUBS_DIR}/configure-nfs-v41.sh" \
  --host="$server_public_ip" \
  --ssh_private_key="$server_ssh_key" \
  --ssh_user="$server_ssh_user"

exports_args=(
  --host="$server_public_ip"
  --ssh_private_key="$server_ssh_key"
  --ssh_user="$server_ssh_user"
  --export_path="$export_path"
)
if [[ -n "$allowed_cidr" ]]; then
  exports_args+=(--allowed_cidr="$allowed_cidr")
else
  exports_args+=(--client_ips="$client_ips_csv")
fi
"${SUBS_DIR}/configure-exports.sh" "${exports_args[@]}"

ufw_args=(
  --host="$server_public_ip"
  --server_private_ip="$server_private_ip"
  --ssh_private_key="$server_ssh_key"
  --ssh_user="$server_ssh_user"
)
if [[ -n "$allowed_cidr" ]]; then
  ufw_args+=(--allowed_cidr="$allowed_cidr")
else
  ufw_args+=(--client_ips="$client_ips_csv")
fi
if [[ -n "$vpc_interface" ]]; then
  ufw_args+=(--vpc_interface="$vpc_interface")
fi
"${SUBS_DIR}/configure-ufw.sh" "${ufw_args[@]}"

for node_id in "${sorted_node_ids[@]}"; do
  log_info "Ensuring NFS client support on node ${node_id} (${node_public_ips[$node_id]})..."
  "${SUBS_DIR}/install-nfs-client.sh" \
    --host="${node_public_ips[$node_id]}" \
    --ssh_private_key="${node_ssh_keys[$node_id]}" \
    --ssh_user="${node_ssh_users[$node_id]}"
done

log_info "NFSv4.1 setup completed. Docker Compose volume example:"
cat <<EOF
volumes:
  nfs-data:
    driver: local
    driver_opts:
      type: nfs
      o: addr=${server_private_ip},${NFS_MOUNT_OPTIONS}
      device: ":${export_path}"
EOF

echo OK
