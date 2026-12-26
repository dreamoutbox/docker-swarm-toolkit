# shellcheck shell=bash
#
# Validates that a Docker Swarm node role is an allowed constant value.
# Requires scripts/shared/constants.sh and scripts/shared/log_error.sh.
#
# Example usage:
#   source "scripts/shared/constants.sh"
#   source "scripts/shared/log_error.sh"
#   source "scripts/shared/validate_role.sh"
#   validate_role "manager"

# Return 0 if role is valid (manager or worker); otherwise log error and return 1.
# Params:
#   $1 - role: Candidate node role string.
validate_role() {
  local role="$1"

  if [[ "$role" == "$ROLE_MANAGER" || "$role" == "$ROLE_WORKER" ]]; then
    return 0
  fi

  log_error "Invalid role '${role}'. Expected '${ROLE_MANAGER}' or '${ROLE_WORKER}'."
  return 1
}
