#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Inspects NFS server and client health and configuration across all nodes
# in a Docker Swarm cluster. Reports every node before returning non-zero if
# any health or security check failed.
#
# Example usage:
#   ./inspect-nfs.sh \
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
SUBS_DIR="${SCRIPT_DIR}/scripts/subs/nfs-inspect"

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

declare -A node_public_ips=()
declare -A node_private_ips=()
declare -A node_ssh_keys=()
declare -A node_ssh_users=()
declare -A node_ids_seen=()

while [[ $# -gt 0 ]]; do
  arg="$1"

  if [[ "$arg" == "-h" || "$arg" == "--help" ]]; then
    cat <<'EOF'
Usage: ./inspect-nfs.sh [OPTIONS]

Global options:
  --ssh_private_key=<path>           Default SSH private key for all nodes
  --ssh_user=<user>                  Default SSH username (default: root)
  --nfs_server_node=<N>              Node index acting as NFS server (default: 1)
  --export_path=<path>               NFS export directory (default: /srv/nfs/docker-data)

Per-node options (N is a positive integer: 1, 2, 3, ...):
  --node_<N>_public_ip=<ip>          Public IP used for SSH (required)
  --node_<N>_private_ip=<ip>         Private VPC IP (required)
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
  log_error "At least one node must be specified."
  exit 1
fi

if [[ -z "${node_ids_seen[$nfs_server_node]:-}" ]]; then
  log_error "Configured --nfs_server_node=${nfs_server_node} was not defined in node arguments."
  exit 1
fi

mapfile -t sorted_node_ids < <(printf '%s\n' "${!node_ids_seen[@]}" | sort -n)

for node_id in "${sorted_node_ids[@]}"; do
  if [[ -z "${node_public_ips[$node_id]:-}" || -z "${node_private_ips[$node_id]:-}" ]]; then
    log_error "Both --node_${node_id}_public_ip and --node_${node_id}_private_ip are required."
    exit 1
  fi

  resolved_key="$(resolve_node_ssh_key "${node_ssh_keys[$node_id]:-}" "$default_ssh_key")"
  validate_file_exists "$resolved_key" "Node ${node_id} SSH private key"
  node_ssh_keys["$node_id"]="$resolved_key"
  node_ssh_users["$node_id"]="${node_ssh_users[$node_id]:-$default_ssh_user}"
done

server_public_ip="${node_public_ips[$nfs_server_node]}"
server_private_ip="${node_private_ips[$nfs_server_node]}"
server_ssh_key="${node_ssh_keys[$nfs_server_node]}"
server_ssh_user="${node_ssh_users[$nfs_server_node]}"

failed_checks=0

if ! "${SUBS_DIR}/inspect-server.sh" \
  --host="$server_public_ip" \
  --ssh_private_key="$server_ssh_key" \
  --ssh_user="$server_ssh_user" \
  --export_path="$export_path"; then
  failed_checks=$((failed_checks + 1))
fi

for node_id in "${sorted_node_ids[@]}"; do
  if ! "${SUBS_DIR}/inspect-client.sh" \
    --host="${node_public_ips[$node_id]}" \
    --server_private_ip="$server_private_ip" \
    --ssh_private_key="${node_ssh_keys[$node_id]}" \
    --ssh_user="${node_ssh_users[$node_id]}"; then
    failed_checks=$((failed_checks + 1))
  fi
done

if (( failed_checks > 0 )); then
  log_error "NFS inspection completed with ${failed_checks} failed node check(s)."
  exit 1
fi

log_info "NFS inspection passed on server (node ${nfs_server_node}) and all ${#sorted_node_ids[@]} node(s)."
echo OK
