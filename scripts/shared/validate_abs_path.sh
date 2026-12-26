# shellcheck shell=bash
#
# Validates that a path is a safe non-root absolute filesystem path without spaces.
# Requires scripts/shared/log_error.sh.
#
# Example usage:
#   source "scripts/shared/log_error.sh"
#   source "scripts/shared/validate_abs_path.sh"
#   validate_abs_path "/srv/nfs/docker-data" "--export_path"

# Return 0 if path is a safe absolute non-root path; otherwise log error and return 1.
# Params:
#   $1 - path: Candidate filesystem path.
#   $2 - flag_name: Flag or field label for error reporting.
validate_abs_path() {
  local path="$1"
  local flag_name="$2"

  if [[ "$path" =~ ^/[A-Za-z0-9._/-]+$ && "$path" != *".."* ]]; then
    return 0
  fi

  log_error "${flag_name} must be a valid non-root absolute path without spaces or '..', got '${path}'."
  return 1
}
