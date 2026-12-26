#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Unit and mocked-SSH integration tests for test-nfs.sh and
# scripts/subs/nfs-test/*.sh (including real execution of container-probe.sh).
#
# Example usage:
#   ./tests/nfs_test_test.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

MOCK_BIN="${TMP_DIR}/bin"
SSH_LOG="${TMP_DIR}/ssh.log"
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

case "$remote_cmd" in
  *"LocalNodeState"*)
    echo "active"
    ;;
  *"docker node ls --format '{{.ID}}|{{.Hostname}}|{{.Status}}|{{.Availability}}|{{.ManagerStatus}}'"*)
    printf '%s\n' $'id1|node1|Ready|Active|Leader\nid2|node2|Ready|Active|Reachable\nid3|node3|Ready|Active|Reachable'
    ;;
  *"docker node ls --format '{{.Status}}|{{.Availability}}'"*)
    printf '%s\n' $'Ready|Active\nReady|Active\nReady|Active'
    ;;
  *"docker config create"*)
    cat >/dev/null
    ;;
  *"docker service ps --format '{{.CurrentState}}'"*)
    printf '%s\n' "${MOCK_PROBE_STATES:-$'Complete 2 seconds ago\nComplete 2 seconds ago\nComplete 1 second ago'}"
    ;;
  *"id -u nobody"*)
    echo "65534:65534"
    ;;
  *"stat -c '%u:%g %n'"*)
    printf '%s\n' "${MOCK_MARKER_STATS:-$'65534:65534 /srv/nfs/docker-data/run/node-node1.txt\n65534:65534 /srv/nfs/docker-data/run/node-node2.txt\n65534:65534 /srv/nfs/docker-data/run/node-node3.txt'}"
    ;;
esac

exit 0
EOF
chmod +x "${MOCK_BIN}/ssh"

export PATH="${MOCK_BIN}:${PATH}"
export MOCK_SSH_LOG="$SSH_LOG"

tests_passed=0

assert_log_contains() {
  local pattern="$1"
  local label="$2"
  if ! grep -Fq -- "$pattern" "$SSH_LOG"; then
    printf 'FAIL [%s]: pattern not found in SSH log: %s\n' "$label" "$pattern" >&2
    cat "$SSH_LOG" >&2
    exit 1
  fi
  tests_passed=$((tests_passed + 1))
}

# --- Test 1: Real POSIX sh execution of container-probe.sh ---
probe_mount="${TMP_DIR}/nfs_mount"
mkdir -p "${probe_mount}/run1"
printf 'peer-node\n' > "${probe_mount}/run1/node-peer-node.txt"

NFS_MOUNT_PATH="$probe_mount" \
RUN_ID="run1" \
EXPECTED_TASKS=2 \
TIMEOUT_SECONDS=4 \
  sh "${REPO_ROOT}/scripts/subs/nfs-test/container-probe.sh" >/dev/null
tests_passed=$((tests_passed + 1))

# --- Test 2: Full test-nfs.sh pass with root_squash verified and cleanup executed ---
: > "$SSH_LOG"
"${REPO_ROOT}/test-nfs.sh" \
  --host=203.0.113.10 \
  --nfs_server_private_ip=10.0.0.10 \
  --ssh_private_key="$KEY_FILE" \
  --expected_nodes=3 >/dev/null

assert_log_contains "docker config create 'nfs-test-cfg-" "creates probe config"
assert_log_contains 'volume-nocopy=true,volume-driver=local,volume-opt=type=nfs,"volume-opt=o=addr=10.0.0.10,rw,nfsvers=4.1,hard,sec=sys,noatime",volume-opt=device=:/srv/nfs/docker-data' "mounts NFSv4.1 hard volume with CSV-quoted options"
assert_log_contains "stat -c '%u:%g %n' '/srv/nfs/docker-data/nfs-test-" "verifies root_squash ownership"
assert_log_contains "docker service rm 'nfs-test-svc-" "cleans up probe service"
assert_log_contains "docker config rm 'nfs-test-cfg-" "cleans up probe config"
assert_log_contains "rm -rf -- '/srv/nfs/docker-data/nfs-test-" "cleans up marker directory"

# --- Test 3: root_squash violation (0:0) fails and still cleans up ---
: > "$SSH_LOG"
if MOCK_MARKER_STATS=$'0:0 /srv/nfs/docker-data/run/node-node1.txt\n65534:65534 /srv/nfs/docker-data/run/node-node2.txt\n65534:65534 /srv/nfs/docker-data/run/node-node3.txt' \
  "${REPO_ROOT}/test-nfs.sh" \
  --host=203.0.113.10 \
  --nfs_server_private_ip=10.0.0.10 \
  --ssh_private_key="$KEY_FILE" \
  --expected_nodes=3 >/dev/null 2>&1; then
  printf 'FAIL [root_squash violation]: expected failure\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

assert_log_contains "docker service rm 'nfs-test-svc-" "cleans up service on root_squash failure"
assert_log_contains "rm -rf -- '/srv/nfs/docker-data/nfs-test-" "cleans up markers on root_squash failure"

# --- Test 4: Probe task failure fails immediately and cleans up ---
: > "$SSH_LOG"
if MOCK_PROBE_STATES=$'Complete 2 seconds ago\nFailed 1 second ago\nComplete 1 second ago' \
  "${REPO_ROOT}/test-nfs.sh" \
  --host=203.0.113.10 \
  --nfs_server_private_ip=10.0.0.10 \
  --ssh_private_key="$KEY_FILE" \
  --expected_nodes=3 >/dev/null 2>&1; then
  printf 'FAIL [probe task failure]: expected failure\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

assert_log_contains "docker service rm 'nfs-test-svc-" "cleans up service on probe failure"

printf 'PASS: all %d assertions succeeded.\n' "$tests_passed"
