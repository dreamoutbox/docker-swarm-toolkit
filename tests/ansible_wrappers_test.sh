#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Unit tests for all ansible/*-ansible.sh wrapper scripts using a mocked
# ansible-playbook binary and temporary inventory file.
#
# Example usage:
#   ./tests/ansible_wrappers_test.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ANSIBLE_DIR="${REPO_ROOT}/ansible"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

MOCK_BIN="${TMP_DIR}/bin"
CALL_LOG="${TMP_DIR}/ansible_calls.log"
TEST_INVENTORY="${TMP_DIR}/inventory.ini"

mkdir -p "$MOCK_BIN"
cp "${ANSIBLE_DIR}/inventory.example.ini" "$TEST_INVENTORY"

cat > "${MOCK_BIN}/ansible-playbook" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

printf 'cwd=%s args=%s\n' "$PWD" "$*" >> "$MOCK_CALL_LOG"
exit 0
EOF
chmod +x "${MOCK_BIN}/ansible-playbook"

export PATH="${MOCK_BIN}:${PATH}"
export MOCK_CALL_LOG="$CALL_LOG"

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
  if ! grep -Fq -- "$pattern" "$CALL_LOG"; then
    printf 'FAIL [%s]: pattern not found in log: %s\n' "$label" "$pattern" >&2
    cat "$CALL_LOG" >&2
    exit 1
  fi
  tests_passed=$((tests_passed + 1))
}

# --- Test 1: setup-docker-swarm-ansible.sh ---
: > "$CALL_LOG"
out="$("${ANSIBLE_DIR}/setup-docker-swarm-ansible.sh" --inventory="$TEST_INVENTORY" --check --diff)"

assert_eq "OK" "$(tail -n 1 <<< "$out")" "setup-docker-swarm-ansible.sh ends with OK"
assert_log_contains "cwd=${REPO_ROOT} args=-i ${TEST_INVENTORY} --check --diff ${ANSIBLE_DIR}/playbooks/setup-docker-swarm.yml" "invokes setup-docker-swarm.yml from repo root"

# --- Test 2: test-docker-swarm-ansible.sh ---
: > "$CALL_LOG"
out="$("${ANSIBLE_DIR}/test-docker-swarm-ansible.sh" --inventory="$TEST_INVENTORY" --expected_nodes=3 --timeout=90)"

assert_eq "OK" "$(tail -n 1 <<< "$out")" "test-docker-swarm-ansible.sh ends with OK"
assert_log_contains "-e expected_nodes=3 -e smoke_timeout_seconds=90" "passes smoke test extra vars"
assert_log_contains "${ANSIBLE_DIR}/playbooks/test-docker-swarm.yml" "targets test-docker-swarm.yml"

# --- Test 3: setup-nfs-ansible.sh ---
: > "$CALL_LOG"
out="$("${ANSIBLE_DIR}/setup-nfs-ansible.sh" --inventory="$TEST_INVENTORY" --allowed_cidr=10.0.0.0/20 --check)"

assert_eq "OK" "$(tail -n 1 <<< "$out")" "setup-nfs-ansible.sh ends with OK"
assert_log_contains "--check -e nfs_export_path=/srv/nfs/docker-data -e nfs_allowed_cidr=10.0.0.0/20" "passes NFS setup vars and --check"
assert_log_contains "${ANSIBLE_DIR}/playbooks/setup-nfs.yml" "targets setup-nfs.yml"

# --- Test 4: inspect-nfs-ansible.sh ---
: > "$CALL_LOG"
out="$("${ANSIBLE_DIR}/inspect-nfs-ansible.sh" --inventory="$TEST_INVENTORY" --export_path=/srv/nfs/custom)"

assert_eq "OK" "$(tail -n 1 <<< "$out")" "inspect-nfs-ansible.sh ends with OK"
assert_log_contains "-e nfs_export_path=/srv/nfs/custom ${ANSIBLE_DIR}/playbooks/inspect-nfs.yml" "targets inspect-nfs.yml with export_path"

# --- Test 5: test-nfs-ansible.sh ---
: > "$CALL_LOG"
out="$("${ANSIBLE_DIR}/test-nfs-ansible.sh" --inventory="$TEST_INVENTORY" --expected_nodes=3 --timeout=45)"

assert_eq "OK" "$(tail -n 1 <<< "$out")" "test-nfs-ansible.sh ends with OK"
assert_log_contains "-e nfs_export_path=/srv/nfs/docker-data -e expected_nodes=3 -e nfs_test_timeout_seconds=45" "passes NFS test vars"
assert_log_contains "${ANSIBLE_DIR}/playbooks/test-nfs.yml" "targets test-nfs.yml"

# --- Test 6: Missing inventory prints helpful error and fails ---
missing_err="$("${ANSIBLE_DIR}/setup-docker-swarm-ansible.sh" --inventory="${TMP_DIR}/does-not-exist.ini" 2>&1 || true)"
if ! grep -Fq "cp ansible/inventory.example.ini ansible/inventory.ini" <<< "$missing_err"; then
  printf 'FAIL [missing inventory hint]: unexpected output: %s\n' "$missing_err" >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

printf 'PASS: all %d assertions succeeded.\n' "$tests_passed"
