# shellcheck shell=bash
#
# Prints a timestamped informational log message to stdout.
#
# Example usage:
#   source "scripts/shared/log_info.sh"
#   log_info "Initializing swarm on <node-1-private-ip>"

# Print an info message prefixed with UTC timestamp.
# Params:
#   $1 - message: Text to log.
log_info() {
  local message="$1"
  printf '[%s] [INFO] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$message"
}
