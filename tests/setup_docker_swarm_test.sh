#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Unit and mocked-SSH integration tests for setup-docker-swarm.sh,
# scripts/shared/*.sh, and scripts/subs/docker-swarm/*.sh.
#
# Example usage:
#   ./tests/setup_docker_swarm_test.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

MOCK_BIN="${TMP_DIR}/bin"
SSH_LOG="${TMP_DIR}/ssh.log"
KEY_DEFAULT="${TMP_DIR}/default_key"
KEY_CUSTOM="${TMP_DIR}/custom_key"

mkdir -p "$MOCK_BIN"
touch "$KEY_DEFAULT" "$KEY_CUSTOM"
chmod 600 "$KEY_DEFAULT" "$KEY_CUSTOM"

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

if [[ "$remote_cmd" == "command -v docker >/dev/null 2>&1" ]]; then
  if [[ ",${MOCK_HOSTS_WITHOUT_DOCKER:-}," == *",${target#*@},"* ]]; then
    exit 1
  fi
  exit 0
fi

if [[ "$remote_cmd" == "command -v curl >/dev/null 2>&1" ]]; then
  exit 0
fi

if [[ "$remote_cmd" == *"docker --version"* ]]; then
  echo "Docker version 27.0.0, build test"
  exit 0
fi

if [[ "$remote_cmd" == *"LocalNodeState"* ]]; then
  if [[ ",${MOCK_ACTIVE_SWARM_HOSTS:-}," == *",${target#*@},"* ]]; then
    echo "active"
  else
    echo "inactive"
  fi
  exit 0
fi

if [[ "$remote_cmd" == *"docker swarm join-token -q 'manager'"* ]]; then
  echo "SWMTKN-1-MANAGER-TOKEN"
  exit 0
fi

if [[ "$remote_cmd" == *"docker swarm join-token -q 'worker'"* ]]; then
  echo "SWMTKN-1-WORKER-TOKEN"
  exit 0
fi

if [[ "$remote_cmd" == *"docker node ls"* ]]; then
  echo "ID HOSTNAME STATUS AVAILABILITY MANAGER STATUS"
  exit 0
fi

exit 0
EOF
chmod +x "${MOCK_BIN}/ssh"

export PATH="${MOCK_BIN}:${PATH}"
export MOCK_SSH_LOG="$SSH_LOG"

tests_passed=0

assert_eq() {
  local expected="$1"
  local actual="$2"
  local label="$3"
  if [[ "$expected" != "$actual" ]]; then
    printf 'FAIL [%s]: expected=%q actual=%q\n' "$label" "$expected" "$actual" >&2
    exit 1
  fi
  tests_passed=$((tests_passed + 1))
}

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

# --- Shared helper unit tests ---
# shellcheck source=../scripts/shared/constants.sh
source "${REPO_ROOT}/scripts/shared/constants.sh"
# shellcheck source=../scripts/shared/log_error.sh
source "${REPO_ROOT}/scripts/shared/log_error.sh"
# shellcheck source=../scripts/shared/default_node_role.sh
source "${REPO_ROOT}/scripts/shared/default_node_role.sh"
# shellcheck source=../scripts/shared/resolve_node_ssh_key.sh
source "${REPO_ROOT}/scripts/shared/resolve_node_ssh_key.sh"
# shellcheck source=../scripts/shared/validate_role.sh
source "${REPO_ROOT}/scripts/shared/validate_role.sh"
# shellcheck source=../scripts/shared/remote_sudo_prefix.sh
source "${REPO_ROOT}/scripts/shared/remote_sudo_prefix.sh"

assert_eq "manager" "$(default_node_role 1)" "node 1 default role"
assert_eq "manager" "$(default_node_role 3)" "node 3 default role"
assert_eq "worker" "$(default_node_role 4)" "node 4 default role"
assert_eq "$KEY_DEFAULT" "$(resolve_node_ssh_key "" "$KEY_DEFAULT")" "fallback SSH key"
assert_eq "$KEY_CUSTOM" "$(resolve_node_ssh_key "$KEY_CUSTOM" "$KEY_DEFAULT")" "custom SSH key"
assert_eq "" "$(remote_sudo_prefix "root")" "root sudo prefix"
assert_eq "sudo" "$(remote_sudo_prefix "ubuntu")" "non-root sudo prefix"

if validate_role "invalid_role" 2>/dev/null; then
  printf 'FAIL [invalid role rejected]: expected non-zero exit\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

# --- Test 1: 3-node setup with Docker install on node 1 and custom key on node 3 ---
: > "$SSH_LOG"
MOCK_HOSTS_WITHOUT_DOCKER="203.0.113.10" MOCK_ACTIVE_SWARM_HOSTS="" \
  "${REPO_ROOT}/setup-docker-swarm.sh" \
  --ssh_private_key="$KEY_DEFAULT" \
  --node_1_public_ip=203.0.113.10 \
  --node_1_private_ip=10.0.0.10 \
  --node_2_public_ip=203.0.113.11 \
  --node_2_private_ip=10.0.0.11 \
  --node_3_public_ip=203.0.113.12 \
  --node_3_private_ip=10.0.0.12 \
  --node_3_ssh_private_key="$KEY_CUSTOM" \
  --node_3_role=manager >/dev/null

assert_log_contains "${KEY_DEFAULT}|root@203.0.113.10|curl -fsSL 'https://get.docker.com' | sh" "node 1 installs docker"
assert_log_not_contains "root@203.0.113.11|curl -fsSL" "node 2 skips docker install"
assert_log_contains "${KEY_DEFAULT}|root@203.0.113.10|docker swarm init --advertise-addr '10.0.0.10'" "node 1 inits swarm"
assert_log_contains "${KEY_DEFAULT}|root@203.0.113.11|docker swarm join --token 'SWMTKN-1-MANAGER-TOKEN' --advertise-addr '10.0.0.11' '10.0.0.10:2377'" "node 2 joins as manager"
assert_log_contains "${KEY_CUSTOM}|root@203.0.113.12|docker swarm join --token 'SWMTKN-1-MANAGER-TOKEN' --advertise-addr '10.0.0.12' '10.0.0.10:2377'" "node 3 joins with custom key"
assert_log_not_contains "join-token -q 'worker'" "3-manager setup does not fetch worker token"
assert_log_contains "${KEY_DEFAULT}|root@203.0.113.10|docker node ls" "verifies swarm nodes"

# --- Test 2: 4-node setup defaults node 4 to worker ---
: > "$SSH_LOG"
MOCK_HOSTS_WITHOUT_DOCKER="" MOCK_ACTIVE_SWARM_HOSTS="" \
  "${REPO_ROOT}/setup-docker-swarm.sh" \
  --ssh_private_key="$KEY_DEFAULT" \
  --node_1_public_ip=203.0.113.10 \
  --node_1_private_ip=10.0.0.10 \
  --node_2_public_ip=203.0.113.11 \
  --node_2_private_ip=10.0.0.11 \
  --node_3_public_ip=203.0.113.12 \
  --node_3_private_ip=10.0.0.12 \
  --node_4_public_ip=203.0.113.13 \
  --node_4_private_ip=10.0.0.13 >/dev/null

assert_log_contains "${KEY_DEFAULT}|root@203.0.113.13|docker swarm join --token 'SWMTKN-1-WORKER-TOKEN' --advertise-addr '10.0.0.13' '10.0.0.10:2377'" "node 4 defaults to worker"

# --- Test 3: Idempotency when nodes are already in an active swarm ---
: > "$SSH_LOG"
MOCK_HOSTS_WITHOUT_DOCKER="" MOCK_ACTIVE_SWARM_HOSTS="203.0.113.10,203.0.113.11" \
  "${REPO_ROOT}/setup-docker-swarm.sh" \
  --ssh_private_key="$KEY_DEFAULT" \
  --node_1_public_ip=203.0.113.10 \
  --node_1_private_ip=10.0.0.10 \
  --node_2_public_ip=203.0.113.11 \
  --node_2_private_ip=10.0.0.11 >/dev/null

assert_log_not_contains "docker swarm init" "active leader skips init"
assert_log_not_contains "docker swarm join --token" "active peer skips join"

# --- Test 4: Non-root SSH user adds sudo ---
: > "$SSH_LOG"
MOCK_HOSTS_WITHOUT_DOCKER="203.0.113.10" MOCK_ACTIVE_SWARM_HOSTS="" \
  "${REPO_ROOT}/setup-docker-swarm.sh" \
  --ssh_private_key="$KEY_DEFAULT" \
  --ssh_user=ubuntu \
  --node_1_public_ip=203.0.113.10 \
  --node_1_private_ip=10.0.0.10 >/dev/null

assert_log_contains "${KEY_DEFAULT}|ubuntu@203.0.113.10|curl -fsSL 'https://get.docker.com' | sudo sh" "non-root installs docker with sudo"
assert_log_contains "${KEY_DEFAULT}|ubuntu@203.0.113.10|sudo docker swarm init --advertise-addr '10.0.0.10'" "non-root runs docker swarm init with sudo"

# --- Test 5: Validation failures ---
if "${REPO_ROOT}/setup-docker-swarm.sh" \
  --ssh_private_key="$KEY_DEFAULT" \
  --node_1_public_ip=203.0.113.10 2>/dev/null; then
  printf 'FAIL [missing private_ip]: expected failure\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

if "${REPO_ROOT}/setup-docker-swarm.sh" \
  --ssh_private_key="$KEY_DEFAULT" \
  --node_1_public_ip=203.0.113.10 \
  --node_1_private_ip=10.0.0.10 \
  --node_1_role=worker 2>/dev/null; then
  printf 'FAIL [no managers]: expected failure\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

printf 'PASS: all %d assertions succeeded.\n' "$tests_passed"
