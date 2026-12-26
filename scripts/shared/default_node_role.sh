# shellcheck shell=bash
#
# Determines the default Docker Swarm role based on a node's 1-based index.
# Nodes 1..3 default to manager (for Raft quorum); 4th+ nodes default to worker.
# Requires scripts/shared/constants.sh to be sourced first.
#
# Example usage:
#   source "scripts/shared/constants.sh"
#   source "scripts/shared/default_node_role.sh"
#   role="$(default_node_role 4)"  # outputs: worker

# Output the default swarm role for a given 1-based node index.
# Params:
#   $1 - node_index: 1-based position of the node in sorted node order.
default_node_role() {
  local node_index="$1"

  if (( node_index <= DEFAULT_MANAGER_COUNT )); then
    printf '%s\n' "$ROLE_MANAGER"
    return 0
  fi

  printf '%s\n' "$ROLE_WORKER"
}
