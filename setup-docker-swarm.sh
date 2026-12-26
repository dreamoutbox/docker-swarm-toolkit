#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Sets up a Docker Swarm cluster across remote nodes over SSH:
#   1. Ensures Docker is installed on every node (installs via get.docker.com if missing).
#   2. Initializes Docker Swarm on the first manager node using its private IP.
#   3. Joins remaining manager nodes (default: nodes 1..3 for Raft consensus).
#   4. Joins worker nodes (default: 4th+ nodes).
#   5. Verifies cluster membership from the primary manager.
#
# Example usage:
#   ./setup-docker-swarm.sh \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --node_1_public_ip=<node-1-public-ip> \
#     --node_1_private_ip=<node-1-private-ip> \
#     --node_2_public_ip=<node-2-public-ip> \
#     --node_2_private_ip=<node-2-private-ip> \
#     --node_3_public_ip=<node-3-public-ip> \
#     --node_3_private_ip=<node-3-private-ip> \
#     --node_3_ssh_private_key=.ssh/id_ed25519 \
#     --node_3_role=manager

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="${SCRIPT_DIR}/scripts/shared"
SUBS_DIR="${SCRIPT_DIR}/scripts/subs/docker-swarm"

# shellcheck source=scripts/shared/constants.sh
source "${SHARED_DIR}/constants.sh"
# shellcheck source=scripts/shared/log_info.sh
source "${SHARED_DIR}/log_info.sh"
# shellcheck source=scripts/shared/log_error.sh
source "${SHARED_DIR}/log_error.sh"
# shellcheck source=scripts/shared/default_node_role.sh
source "${SHARED_DIR}/default_node_role.sh"
# shellcheck source=scripts/shared/validate_role.sh
source "${SHARED_DIR}/validate_role.sh"
# shellcheck source=scripts/shared/validate_file_exists.sh
source "${SHARED_DIR}/validate_file_exists.sh"
# shellcheck source=scripts/shared/resolve_node_ssh_key.sh
source "${SHARED_DIR}/resolve_node_ssh_key.sh"

default_ssh_key=""
default_ssh_user="$DEFAULT_SSH_USER"

declare -A node_public_ips=()
declare -A node_private_ips=()
declare -A node_ssh_keys=()
declare -A node_ssh_users=()
declare -A node_roles=()
declare -A node_ids_seen=()

while [[ $# -gt 0 ]]; do
  arg="$1"

  if [[ "$arg" == "-h" || "$arg" == "--help" ]]; then
    cat <<'EOF'
Usage: ./setup-docker-swarm.sh [OPTIONS]

Global options:
  --ssh_private_key=<path>           Default SSH private key for all nodes
  --ssh_user=<user>                  Default SSH username (default: root)

Per-node options (N is a positive integer: 1, 2, 3, ...):
  --node_<N>_public_ip=<ip>          Public IP used for SSH (required)
  --node_<N>_private_ip=<ip>         Private IP used for Swarm advertise-addr (required)
  --node_<N>_ssh_private_key=<path>  Optional per-node SSH key (falls back to --ssh_private_key)
  --node_<N>_ssh_user=<user>         Optional per-node SSH user (falls back to --ssh_user)
  --node_<N>_role=<manager|worker>   Optional role (default: manager for first 3 nodes, worker for 4th+)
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
  elif [[ "$flag" =~ ^--node_([1-9][0-9]*)_(public_ip|private_ip|ssh_private_key|ssh_user|role)$ ]]; then
    node_id="${BASH_REMATCH[1]}"
    field="${BASH_REMATCH[2]}"
    node_ids_seen["$node_id"]=1

    case "$field" in
      public_ip) node_public_ips["$node_id"]="$value" ;;
      private_ip) node_private_ips["$node_id"]="$value" ;;
      ssh_private_key) node_ssh_keys["$node_id"]="$value" ;;
      ssh_user) node_ssh_users["$node_id"]="$value" ;;
      role) node_roles["$node_id"]="$value" ;;
    esac
  else
    log_error "Unknown option: ${flag}"
    exit 1
  fi

  shift
done

if [[ ${#node_ids_seen[@]} -eq 0 ]]; then
  log_error "At least one node must be specified (e.g. --node_1_public_ip=... --node_1_private_ip=...)."
  exit 1
fi

mapfile -t sorted_node_ids < <(printf '%s\n' "${!node_ids_seen[@]}" | sort -n)

manager_nodes=()
worker_nodes=()
position=0

for node_id in "${sorted_node_ids[@]}"; do
  position=$((position + 1))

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

  resolved_role="${node_roles[$node_id]:-}"
  if [[ -z "$resolved_role" ]]; then
    resolved_role="$(default_node_role "$position")"
  fi
  validate_role "$resolved_role"
  node_roles["$node_id"]="$resolved_role"

  if [[ "$resolved_role" == "$ROLE_MANAGER" ]]; then
    manager_nodes+=("$node_id")
  else
    worker_nodes+=("$node_id")
  fi
done

if [[ ${#manager_nodes[@]} -eq 0 ]]; then
  log_error "At least one ${ROLE_MANAGER} node is required to initialize Docker Swarm."
  exit 1
fi

log_info "Starting Docker Swarm setup for ${#sorted_node_ids[@]} node(s): ${#manager_nodes[@]} manager(s), ${#worker_nodes[@]} worker(s)."

for node_id in "${sorted_node_ids[@]}"; do
  log_info "Ensuring Docker on node ${node_id} (${node_public_ips[$node_id]}, role=${node_roles[$node_id]})..."
  "${SUBS_DIR}/install-docker.sh" \
    --host="${node_public_ips[$node_id]}" \
    --ssh_private_key="${node_ssh_keys[$node_id]}" \
    --ssh_user="${node_ssh_users[$node_id]}"
done

leader_id="${manager_nodes[0]}"
leader_public_ip="${node_public_ips[$leader_id]}"
leader_private_ip="${node_private_ips[$leader_id]}"
leader_ssh_key="${node_ssh_keys[$leader_id]}"
leader_ssh_user="${node_ssh_users[$leader_id]}"

log_info "Using node ${leader_id} (${leader_public_ip} / ${leader_private_ip}) as primary swarm manager."
"${SUBS_DIR}/init-swarm.sh" \
  --host="$leader_public_ip" \
  --private_ip="$leader_private_ip" \
  --ssh_private_key="$leader_ssh_key" \
  --ssh_user="$leader_ssh_user"

if [[ ${#manager_nodes[@]} -gt 1 ]]; then
  manager_token="$("${SUBS_DIR}/get-join-token.sh" \
    --host="$leader_public_ip" \
    --role="$ROLE_MANAGER" \
    --ssh_private_key="$leader_ssh_key" \
    --ssh_user="$leader_ssh_user")"

  for manager_id in "${manager_nodes[@]:1}"; do
    log_info "Joining manager node ${manager_id} (${node_public_ips[$manager_id]})..."
    "${SUBS_DIR}/join-swarm.sh" \
      --host="${node_public_ips[$manager_id]}" \
      --private_ip="${node_private_ips[$manager_id]}" \
      --manager_ip="$leader_private_ip" \
      --token="$manager_token" \
      --ssh_private_key="${node_ssh_keys[$manager_id]}" \
      --ssh_user="${node_ssh_users[$manager_id]}"
  done
fi

if [[ ${#worker_nodes[@]} -gt 0 ]]; then
  worker_token="$("${SUBS_DIR}/get-join-token.sh" \
    --host="$leader_public_ip" \
    --role="$ROLE_WORKER" \
    --ssh_private_key="$leader_ssh_key" \
    --ssh_user="$leader_ssh_user")"

  for worker_id in "${worker_nodes[@]}"; do
    log_info "Joining worker node ${worker_id} (${node_public_ips[$worker_id]})..."
    "${SUBS_DIR}/join-swarm.sh" \
      --host="${node_public_ips[$worker_id]}" \
      --private_ip="${node_private_ips[$worker_id]}" \
      --manager_ip="$leader_private_ip" \
      --token="$worker_token" \
      --ssh_private_key="${node_ssh_keys[$worker_id]}" \
      --ssh_user="${node_ssh_users[$worker_id]}"
  done
fi

"${SUBS_DIR}/verify-swarm.sh" \
  --host="$leader_public_ip" \
  --ssh_private_key="$leader_ssh_key" \
  --ssh_user="$leader_ssh_user"

log_info "Docker Swarm setup completed successfully."
echo OK
