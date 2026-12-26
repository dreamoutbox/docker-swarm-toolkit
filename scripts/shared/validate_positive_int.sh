# shellcheck shell=bash
#
# Validates that a value is a positive integer (1, 2, 3, ...).
# Requires scripts/shared/log_error.sh.
#
# Example usage:
#   source "scripts/shared/log_error.sh"
#   source "scripts/shared/validate_positive_int.sh"
#   validate_positive_int "3" "--expected_nodes"

# Return 0 if value is a positive integer; otherwise log error and return 1.
# Params:
#   $1 - value: Candidate numeric string.
#   $2 - flag_name: Flag or field label for error reporting.
validate_positive_int() {
  local value="$1"
  local flag_name="$2"

  if [[ "$value" =~ ^[1-9][0-9]*$ ]]; then
    return 0
  fi

  log_error "${flag_name} must be a positive integer, got '${value}'."
  return 1
}
