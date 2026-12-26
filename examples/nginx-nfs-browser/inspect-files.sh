#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Inspects the mounted NFS directory inside the running nginx container on each
# Swarm node. Optionally asserts that --expected_file exists on every node.
#
# Example usage:
#   ./examples/nginx-nfs-browser/inspect-files.sh \
#     --ssh_private_key=.ssh/id_ed25519 \
#     --node_1_public_ip=<node-1-public-ip> \
#     --node_2_public_ip=<node-2-public-ip> \
#     --node_3_public_ip=<node-3-public-ip> \
#     --expected_file=hello.txt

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
# shellcheck source=../../scripts/shared/resolve_node_ssh_key.sh
source "${SHARED_DIR}/resolve_node_ssh_key.sh"
# shellcheck source=../../scripts/shared/remote_sudo_prefix.sh
source "${SHARED_DIR}/remote_sudo_prefix.sh"
# shellcheck source=../../scripts/shared/run_remote_command.sh
source "${SHARED_DIR}/run_remote_command.sh"
# shellcheck source=constants.sh
source "${SCRIPT_DIR}/constants.sh"

default_ssh_key=""
default_ssh_user="$DEFAULT_SSH_USER"
stack_name="$DEFAULT_EXAMPLE_STACK_NAME"
expected_file=""

declare -A node_public_ips=()
declare -A node_ssh_keys=()
declare -A node_ssh_users=()
declare -A node_ids_seen=()

while [[ $# -gt 0 ]]; do
  arg="$1"

  if [[ "$arg" == "-h" || "$arg" == "--help" ]]; then
    cat <<'EOF'
Usage: ./examples/nginx-nfs-browser/inspect-files.sh [OPTIONS]

Global options:
  --ssh_private_key=<path>           Default SSH private key for all nodes
  --ssh_user=<user>                  Default SSH username (default: root)
  --stack_name=<name>                Docker stack name (default: nfs-browser)
  --expected_file=<filename>         Optional filename that must exist on every node

Per-node options (N is a positive integer: 1, 2, 3, ...):
  --node_<N>_public_ip=<ip>          Public IP used for SSH (required)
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
  elif [[ "$flag" == "--stack_name" ]]; then
    stack_name="$value"
  elif [[ "$flag" == "--expected_file" ]]; then
    expected_file="$value"
  elif [[ "$flag" =~ ^--node_([1-9][0-9]*)_(public_ip|ssh_private_key|ssh_user)$ ]]; then
    node_id="${BASH_REMATCH[1]}"
    field="${BASH_REMATCH[2]}"
    node_ids_seen["$node_id"]=1

    case "$field" in
      public_ip) node_public_ips["$node_id"]="$value" ;;
      ssh_private_key) node_ssh_keys["$node_id"]="$value" ;;
      ssh_user) node_ssh_users["$node_id"]="$value" ;;
    esac
  else
    log_error "Unknown option: ${flag}"
    exit 1
  fi

  shift
done

if [[ ! "$stack_name" =~ ^[A-Za-z0-9_-]+$ ]]; then
  log_error "Invalid --stack_name '${stack_name}'."
  exit 1
fi

if [[ -n "$expected_file" && ( ! "$expected_file" =~ ^[A-Za-z0-9._-]+$ || "$expected_file" == "." || "$expected_file" == ".." ) ]]; then
  log_error "Invalid --expected_file '${expected_file}'."
  exit 1
fi

if [[ ${#node_ids_seen[@]} -eq 0 ]]; then
  log_error "At least one node must be specified (e.g. --node_1_public_ip=...)."
  exit 1
fi

mapfile -t sorted_node_ids < <(printf '%s\n' "${!node_ids_seen[@]}" | sort -n)

for node_id in "${sorted_node_ids[@]}"; do
  if [[ -z "${node_public_ips[$node_id]:-}" ]]; then
    log_error "Missing --node_${node_id}_public_ip."
    exit 1
  fi
  resolved_key="$(resolve_node_ssh_key "${node_ssh_keys[$node_id]:-}" "$default_ssh_key")"
  validate_file_exists "$resolved_key" "Node ${node_id} SSH private key"
  node_ssh_keys["$node_id"]="$resolved_key"
  node_ssh_users["$node_id"]="${node_ssh_users[$node_id]:-$default_ssh_user}"
done

service_label="com.docker.swarm.service.name=${stack_name}_${EXAMPLE_NGINX_SERVICE_SUFFIX}"
failures=0

for node_id in "${sorted_node_ids[@]}"; do
  host="${node_public_ips[$node_id]}"
  ssh_key="${node_ssh_keys[$node_id]}"
  ssh_user="${node_ssh_users[$node_id]}"
  sudo_prefix="$(remote_sudo_prefix "$ssh_user")"

  log_info "=== Node ${node_id} (${host}): ${EXAMPLE_NGINX_HTML_DIR} ==="
  container_id="$(run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "${sudo_prefix:+$sudo_prefix }docker ps --filter 'label=${service_label}' --format '{{.ID}}'" | head -n 1)"

  if [[ -z "$container_id" ]]; then
    log_error "[FAIL] No running container found for service '${stack_name}_${EXAMPLE_NGINX_SERVICE_SUFFIX}' on node ${node_id} (${host})."
    failures=$((failures + 1))
    continue
  fi

  run_remote_command \
    "$ssh_key" \
    "$ssh_user" \
    "$host" \
    "${sudo_prefix:+$sudo_prefix }docker exec '${container_id}' ls -la '${EXAMPLE_NGINX_HTML_DIR}'"

  if [[ -n "$expected_file" ]]; then
    if run_remote_command \
      "$ssh_key" \
      "$ssh_user" \
      "$host" \
      "${sudo_prefix:+$sudo_prefix }docker exec '${container_id}' test -f '${EXAMPLE_NGINX_HTML_DIR}/${expected_file}'"; then
      log_info "[OK] '${expected_file}' exists on node ${node_id} (${host})."
    else
      log_error "[FAIL] '${expected_file}' NOT found on node ${node_id} (${host})."
      failures=$((failures + 1))
    fi
  fi
done

if (( failures > 0 )); then
  log_error "NFS directory inspection failed on ${failures} node(s)."
  exit 1
fi

log_info "NFS directory inspection passed across all ${#sorted_node_ids[@]} node(s)."
echo OK
