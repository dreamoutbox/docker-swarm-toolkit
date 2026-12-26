# shellcheck shell=bash
#
# Prints a timestamped error log message to stderr.
#
# Example usage:
#   source "scripts/shared/log_error.sh"
#   log_error "SSH key file not found: .ssh/id_ed25519"

# Print an error message prefixed with UTC timestamp to stderr.
# Params:
#   $1 - message: Error text to log.
log_error() {
  local message="$1"
  printf '[%s] [ERROR] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$message" >&2
}
