# shellcheck shell=bash
#
# Resolves a node's SSH private key with fallback to the default SSH key.
#
# Example usage:
#   source "scripts/shared/resolve_node_ssh_key.sh"
#   key="$(resolve_node_ssh_key "" ".ssh/id_ed25519")"

# Output the node-specific SSH key if set, otherwise fall back to the default key.
# Params:
#   $1 - node_key: Optional per-node SSH private key path.
#   $2 - default_key: Fallback global SSH private key path.
resolve_node_ssh_key() {
  local node_key="$1"
  local default_key="$2"

  if [[ -n "$node_key" ]]; then
    printf '%s\n' "$node_key"
    return 0
  fi

  printf '%s\n' "$default_key"
}
