#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Unit and mocked-SSH integration tests for setup-nfs.sh and scripts/subs/nfs/*.sh.
#
# Example usage:
#   ./tests/nfs_setup_test.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

MOCK_BIN="${TMP_DIR}/bin"
SSH_LOG="${TMP_DIR}/ssh.log"
STDIN_LOG="${TMP_DIR}/stdin.log"
KEY_FILE="${TMP_DIR}/test_key"

mkdir -p "$MOCK_BIN"
touch "$KEY_FILE"
chmod 600 "$KEY_FILE"

cat > "${MOCK_BIN}/ssh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

ssh_key=""
target=""
remote_cmd=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -i)
      ssh_key="$2"
      shift 2
      ;;
    -o)
      shift 2
      ;;
    *)
      if [[ -z "$target" ]]; then
        target="$1"
      else
        remote_cmd="$1"
      fi
      shift
      ;;
  esac
done

printf '%s|%s|%s\n' "$ssh_key" "$target" "$remote_cmd" >> "$MOCK_SSH_LOG"

if [[ "$remote_cmd" == *"tee '/etc/exports.d/docker-swarm.exports'"* ]]; then
  cat >> "$MOCK_STDIN_LOG"
  exit 0
fi

if [[ "$remote_cmd" == "dpkg -s 'nfs-kernel-server' >/dev/null 2>&1" ]]; then
  exit "${MOCK_SERVER_PKG_MISSING:-0}"
fi

if [[ "$remote_cmd" == "dpkg -s 'nfs-common' >/dev/null 2>&1" ]]; then
  if [[ ",${MOCK_CLIENTS_MISSING_PKG:-}," == *",${target#*@},"* ]]; then
    exit 1
  fi
  exit 0
fi

if [[ "$remote_cmd" == *"ufw status"* ]]; then
  printf 'Status: %s\n' "${MOCK_UFW_STATE:-inactive}"
  exit 0
fi

if [[ "$remote_cmd" == *"ip -o addr show to"* ]]; then
  echo "3: eth1    inet 10.0.0.10/20 brd 10.0.15.255 scope global eth1"
  exit 0
fi

exit 0
EOF
chmod +x "${MOCK_BIN}/ssh"

export PATH="${MOCK_BIN}:${PATH}"
export MOCK_SSH_LOG="$SSH_LOG"
export MOCK_STDIN_LOG="$STDIN_LOG"

tests_passed=0

assert_log_contains() {
  local file="$1"
  local pattern="$2"
  local label="$3"
  if ! grep -Fq -- "$pattern" "$file"; then
    printf 'FAIL [%s]: pattern not found in %s: %s\n' "$label" "$file" "$pattern" >&2
    cat "$file" >&2
    exit 1
  fi
  tests_passed=$((tests_passed + 1))
}

assert_log_not_contains() {
  local file="$1"
  local pattern="$2"
  local label="$3"
  if grep -Fq -- "$pattern" "$file"; then
    printf 'FAIL [%s]: unexpected pattern found in %s: %s\n' "$label" "$file" "$pattern" >&2
    cat "$file" >&2
    exit 1
  fi
  tests_passed=$((tests_passed + 1))
}

# --- Test 1: 3-node setup with per-node private IP exports and inactive UFW ---
: > "$SSH_LOG"
: > "$STDIN_LOG"
MOCK_SERVER_PKG_MISSING=1 \
MOCK_CLIENTS_MISSING_PKG="203.0.113.11" \
MOCK_UFW_STATE="inactive" \
  "${REPO_ROOT}/setup-nfs.sh" \
  --ssh_private_key="$KEY_FILE" \
  --node_1_public_ip=203.0.113.10 \
  --node_1_private_ip=10.0.0.10 \
  --node_2_public_ip=203.0.113.11 \
  --node_2_private_ip=10.0.0.11 \
  --node_3_public_ip=203.0.113.12 \
  --node_3_private_ip=10.0.0.12 >/dev/null

assert_log_contains "$SSH_LOG" "root@203.0.113.10|apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq 'nfs-kernel-server'" "installs nfs-kernel-server"
assert_log_contains "$SSH_LOG" "chown 'nobody:nogroup' '/srv/nfs/docker-data'" "sets nobody:nogroup ownership"
assert_log_contains "$SSH_LOG" "nfsconf --set nfsd vers3 n && nfsconf --set nfsd vers4 y && nfsconf --set nfsd vers4.1 y" "enforces NFSv4.1 only"
assert_log_contains "$STDIN_LOG" "/srv/nfs/docker-data 10.0.0.10(rw,sync,no_subtree_check,root_squash,sec=sys) 10.0.0.11(rw,sync,no_subtree_check,root_squash,sec=sys) 10.0.0.12(rw,sync,no_subtree_check,root_squash,sec=sys)" "exports scoped to node private IPs"
assert_log_contains "$SSH_LOG" "exportfs -arv" "reloads exports"
assert_log_not_contains "$SSH_LOG" "ufw allow" "skips UFW rules when inactive"
assert_log_contains "$SSH_LOG" "root@203.0.113.11|apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq 'nfs-common'" "installs nfs-common on missing client"
assert_log_not_contains "$SSH_LOG" "root@203.0.113.12|apt-get install -y -qq 'nfs-common'" "skips nfs-common install when already present"

# --- Test 2: Active UFW adds per-client 2049/tcp rules on detected eth1 and supports --allowed_cidr ---
: > "$SSH_LOG"
: > "$STDIN_LOG"
MOCK_SERVER_PKG_MISSING=0 \
MOCK_CLIENTS_MISSING_PKG="" \
MOCK_UFW_STATE="active" \
  "${REPO_ROOT}/setup-nfs.sh" \
  --ssh_private_key="$KEY_FILE" \
  --allowed_cidr=10.0.0.0/20 \
  --node_1_public_ip=203.0.113.10 \
  --node_1_private_ip=10.0.0.10 \
  --node_2_public_ip=203.0.113.11 \
  --node_2_private_ip=10.0.0.11 >/dev/null

assert_log_contains "$STDIN_LOG" "/srv/nfs/docker-data 10.0.0.0/20(rw,sync,no_subtree_check,root_squash,sec=sys)" "exports scoped to allowed_cidr"
assert_log_contains "$SSH_LOG" "ufw allow in on 'eth1' from '10.0.0.0/20' to any port '2049' proto tcp" "adds UFW rule on auto-detected eth1"

# --- Test 3: Rejects unsafe export_path ---
if "${REPO_ROOT}/setup-nfs.sh" \
  --ssh_private_key="$KEY_FILE" \
  --export_path="/srv/../etc" \
  --node_1_public_ip=203.0.113.10 \
  --node_1_private_ip=10.0.0.10 2>/dev/null; then
  printf 'FAIL [unsafe export_path]: expected failure\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

printf 'PASS: all %d assertions succeeded.\n' "$tests_passed"
