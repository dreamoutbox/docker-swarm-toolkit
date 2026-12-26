#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Checks if uv is installed locally and installs it via the official Astral
# install script if missing.
#
# Example usage:
#   ./scripts/subs/ansible/install-uv.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="${SCRIPT_DIR}/../../shared"

# shellcheck source=../../shared/constants.sh
source "${SHARED_DIR}/constants.sh"
# shellcheck source=../../shared/log_info.sh
source "${SHARED_DIR}/log_info.sh"
# shellcheck source=../../shared/log_error.sh
source "${SHARED_DIR}/log_error.sh"
# shellcheck source=../../shared/ensure_local_bin_path.sh
source "${SHARED_DIR}/ensure_local_bin_path.sh"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      echo "Usage: ./scripts/subs/ansible/install-uv.sh"
      exit 0
      ;;
    *)
      log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
done

ensure_local_bin_path

if command -v uv >/dev/null 2>&1; then
  log_info "uv is already installed: $(uv --version)"
  exit 0
fi

if ! command -v curl >/dev/null 2>&1; then
  log_error "curl is required to install uv."
  exit 1
fi

log_info "uv not found. Installing via ${UV_INSTALL_URL}..."
curl -LsSf "$UV_INSTALL_URL" | sh

ensure_local_bin_path

if ! command -v uv >/dev/null 2>&1; then
  log_error "uv installation completed, but 'uv' is still not on PATH."
  exit 1
fi

log_info "uv installed: $(uv --version)"
