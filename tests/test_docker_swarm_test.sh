#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Unit and mocked-SSH integration tests for test-docker-swarm.sh and
# scripts/subs/docker-swarm-test/*.sh.
#
# Example usage:
#   ./tests/test_docker_swarm_test.sh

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

if [[ "$remote_cmd" == *"LocalNodeState"* ]]; then
  echo "${MOCK_SWARM_STATE:-active}"
  exit 0
fi

if [[ "$remote_cmd" == *"docker node ls --format '{{.ID}}|{{.Hostname}}|{{.Status}}|{{.Availability}}|{{.ManagerStatus}}'"* ]]; then
  printf '%s\n' "${MOCK_NODE_LS_ROWS}"
  exit 0
fi

if [[ "$remote_cmd" == *"docker node ls --format '{{.Status}}|{{.Availability}}'"* ]]; then
  printf '%s\n' "${MOCK_READY_ROWS}"
  exit 0
fi

if [[ "$remote_cmd" == *"docker service ps --filter 'desired-state=running'"* ]]; then
  printf '%s\n' "${MOCK_TASK_STATES}"
  exit 0
fi

if [[ "$remote_cmd" == *"getent ahosts"* ]]; then
  printf '%s\n' "${MOCK_AHOSTS_OUTPUT}"
  exit 0
fi

if [[ "$remote_cmd" == *"wget -qO /dev/null"* ]]; then
  if [[ -n "${MOCK_FAIL_WGET_PATTERN:-}" && "$remote_cmd" == *"${MOCK_FAIL_WGET_PATTERN}"* ]]; then
    exit 1
  fi
  exit 0
fi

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

assert_log_not_contains() {
  local pattern="$1"
  local label="$2"
  if grep -Fq -- "$pattern" "$SSH_LOG"; then
    printf 'FAIL [%s]: unexpected pattern found in SSH log: %s\n' "$label" "$pattern" >&2
    cat "$SSH_LOG" >&2
    exit 1
  fi
  tests_passed=$((tests_passed + 1))
}

HEALTHY_NODES=$'id1|node1|Ready|Active|Leader\nid2|node2|Ready|Active|Reachable\nid3|node3|Ready|Active|Reachable'
HEALTHY_READY=$'Ready|Active\nReady|Active\nReady|Active'
HEALTHY_TASKS=$'Running 10 seconds ago\nRunning 9 seconds ago\nRunning 8 seconds ago'
HEALTHY_AHOSTS=$'10.255.0.10     STREAM tasks.swarm-smoke\n10.255.0.11     STREAM tasks.swarm-smoke\n10.255.0.12     STREAM tasks.swarm-smoke'

# --- Test 1: Healthy 3-node cluster end-to-end ---
: > "$SSH_LOG"
MOCK_NODE_LS_ROWS="$HEALTHY_NODES" \
MOCK_READY_ROWS="$HEALTHY_READY" \
MOCK_TASK_STATES="$HEALTHY_TASKS" \
MOCK_AHOSTS_OUTPUT="$HEALTHY_AHOSTS" \
  "${REPO_ROOT}/test-docker-swarm.sh" \
  --host=203.0.113.10 \
  --ssh_private_key="$KEY_FILE" \
  --expected_nodes=3 >/dev/null

assert_log_contains "docker network create --driver overlay --attachable 'swarm-smoke-net-" "creates overlay network"
assert_log_contains "docker service create --detach --name 'swarm-smoke-svc-" "deploys global smoke service"
assert_log_contains "--mode global" "uses global scheduling mode"
assert_log_contains "http://10.255.0.10:80" "probes node 1 task endpoint"
assert_log_contains "http://10.255.0.11:80" "probes node 2 task endpoint"
assert_log_contains "http://10.255.0.12:80" "probes node 3 task endpoint"
assert_log_contains "docker service rm 'swarm-smoke-svc-" "cleans up smoke service"
assert_log_contains "docker network rm 'swarm-smoke-net-" "cleans up overlay network"

# --- Test 2: Overlay probe failure still cleans up temporary resources ---
: > "$SSH_LOG"
if MOCK_NODE_LS_ROWS="$HEALTHY_NODES" \
   MOCK_READY_ROWS="$HEALTHY_READY" \
   MOCK_TASK_STATES="$HEALTHY_TASKS" \
   MOCK_AHOSTS_OUTPUT="$HEALTHY_AHOSTS" \
   MOCK_FAIL_WGET_PATTERN="10.255.0.12" \
   "${REPO_ROOT}/test-docker-swarm.sh" \
   --host=203.0.113.10 \
   --ssh_private_key="$KEY_FILE" \
   --expected_nodes=3 >/dev/null 2>&1; then
  printf 'FAIL [overlay failure]: expected non-zero exit\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

assert_log_contains "docker service rm 'swarm-smoke-svc-" "cleanup removes service on failure"
assert_log_contains "docker network rm 'swarm-smoke-net-" "cleanup removes network on failure"

# --- Test 3: Down node fails node check before deploying service ---
: > "$SSH_LOG"
if MOCK_NODE_LS_ROWS=$'id1|node1|Ready|Active|Leader\nid2|node2|Down|Active|Unreachable' \
   "${REPO_ROOT}/test-docker-swarm.sh" \
   --host=203.0.113.10 \
   --ssh_private_key="$KEY_FILE" \
   --expected_nodes=2 >/dev/null 2>&1; then
  printf 'FAIL [down node]: expected non-zero exit\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

assert_log_not_contains "docker service create" "does not deploy when node check fails"

# --- Test 4: Fewer nodes than expected fails ---
: > "$SSH_LOG"
if MOCK_NODE_LS_ROWS="$HEALTHY_NODES" \
   "${REPO_ROOT}/test-docker-swarm.sh" \
   --host=203.0.113.10 \
   --ssh_private_key="$KEY_FILE" \
   --expected_nodes=4 >/dev/null 2>&1; then
  printf 'FAIL [fewer than expected nodes]: expected non-zero exit\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

# --- Test 5: Non-root SSH user prefixes sudo ---
: > "$SSH_LOG"
MOCK_NODE_LS_ROWS="$HEALTHY_NODES" \
MOCK_READY_ROWS="$HEALTHY_READY" \
MOCK_TASK_STATES="$HEALTHY_TASKS" \
MOCK_AHOSTS_OUTPUT="$HEALTHY_AHOSTS" \
  "${REPO_ROOT}/test-docker-swarm.sh" \
  --host=203.0.113.10 \
  --ssh_private_key="$KEY_FILE" \
  --ssh_user=ubuntu >/dev/null

assert_log_contains "${KEY_FILE}|ubuntu@203.0.113.10|sudo docker network create" "non-root prefixes sudo on network create"
assert_log_contains "${KEY_FILE}|ubuntu@203.0.113.10|sudo docker service rm" "non-root prefixes sudo on cleanup"

printf 'PASS: all %d assertions succeeded.\n' "$tests_passed"
