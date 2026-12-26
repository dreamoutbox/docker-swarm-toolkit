# shellcheck shell=bash
#
# Prepends $HOME/.local/bin to PATH when present and not already listed,
# ensuring tools installed by uv's installer are immediately discoverable.
#
# Example usage:
#   source "scripts/shared/ensure_local_bin_path.sh"
#   ensure_local_bin_path

# Ensure $HOME/.local/bin is in PATH if the directory exists.
ensure_local_bin_path() {
  local local_bin="${HOME}/.local/bin"

  if [[ -d "$local_bin" && ":${PATH}:" != *":${local_bin}:"* ]]; then
    export PATH="${local_bin}:${PATH}"
  fi
}
