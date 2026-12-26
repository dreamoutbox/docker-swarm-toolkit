# shellcheck shell=bash
#
# Validates that a required file path is provided, exists, and is readable.
# Requires scripts/shared/log_error.sh.
#
# Example usage:
#   source "scripts/shared/log_error.sh"
#   source "scripts/shared/validate_file_exists.sh"
#   validate_file_exists ".ssh/id_ed25519" "SSH private key"

# Return 0 if file exists and is readable; otherwise log error and return 1.
# Params:
#   $1 - file_path: Path to check.
#   $2 - label: Human-readable description for error messages.
validate_file_exists() {
  local file_path="$1"
  local label="$2"

  if [[ -z "$file_path" ]]; then
    log_error "${label} path is required."
    return 1
  fi

  if [[ ! -f "$file_path" || ! -r "$file_path" ]]; then
    log_error "${label} not found or not readable: ${file_path}"
    return 1
  fi

  return 0
}
