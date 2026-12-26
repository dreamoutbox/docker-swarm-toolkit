# shellcheck shell=bash
# shellcheck disable=SC2034
#
# Shared readonly constants for the nginx-nfs-browser example scripts.
#
# Example usage:
#   source "examples/nginx-nfs-browser/constants.sh"

if [[ -n "${NGINX_NFS_EXAMPLE_CONSTANTS_LOADED:-}" ]]; then
  return 0
fi
readonly NGINX_NFS_EXAMPLE_CONSTANTS_LOADED=1

readonly DEFAULT_EXAMPLE_STACK_NAME="nfs-browser"
readonly DEFAULT_EXAMPLE_NGINX_PORT=8080
readonly EXAMPLE_NGINX_SERVICE_SUFFIX="nginx"
readonly EXAMPLE_NGINX_HTML_DIR="/usr/share/nginx/html"
readonly EXAMPLE_REMOTE_STAGE_PREFIX="/tmp/swarm-example-"
