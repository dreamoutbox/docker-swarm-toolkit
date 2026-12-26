#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Unit and mocked-SSH integration tests for examples/nginx-nfs-browser/*.sh.
#
# Example usage:
#   ./tests/example_nginx_nfs_browser_test.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
EXAMPLE_DIR="${REPO_ROOT}/examples/nginx-nfs-browser"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

MOCK_BIN="${TMP_DIR}/bin"
SSH_LOG="${TMP_DIR}/ssh.log"
STDIN_LOG="${TMP_DIR}/stdin.log"
KEY_FILE="${TMP_DIR}/test_key"
SAMPLE_LOCAL_FILE="${TMP_DIR}/sample.txt"

mkdir -p "$MOCK_BIN"
touch "$KEY_FILE"
chmod 600 "$KEY_FILE"
printf 'uploaded local content\n' > "$SAMPLE_LOCAL_FILE"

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
  *"tar -C"*)
    cat >/dev/null
    ;;
  *"tee '/mnt/nfs-test/"*)
    cat >> "$MOCK_STDIN_LOG"
    ;;
  *"docker ps --filter"*)
    echo "abc123def456"
    ;;
  *"ls -la '/usr/share/nginx/html'"*)
    echo "-rw-r--r-- 1 nobody nogroup 28 Dec 26 13:50 hello.txt"
    ;;
  *"test -f '/usr/share/nginx/html/"*)
    if [[ ",${MOCK_MISSING_FILE_HOSTS:-}," == *",${target#*@},"* ]]; then
      exit 1
    fi
    ;;
esac

exit 0
EOF
chmod +x "${MOCK_BIN}/ssh"

export PATH="${MOCK_BIN}:${PATH}"
export MOCK_SSH_LOG="$SSH_LOG"
export MOCK_STDIN_LOG="$STDIN_LOG"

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

# --- Test 1: docker-compose.yml enforces nocopy: true for root_squash NFS ---
assert_log_contains "${EXAMPLE_DIR}/docker-compose.yml" "nocopy: true" "compose disables copy-up for root_squash NFS"

# --- Test 2: deploy.sh uploads stack and deploys with env vars, prints OK ---
: > "$SSH_LOG"
deploy_out="$("${EXAMPLE_DIR}/deploy.sh" \
  --host=203.0.113.10 \
  --nfs_server_private_ip=10.0.0.10 \
  --ssh_private_key="$KEY_FILE" \
  --port=8080)"

assert_eq "OK" "$(tail -n 1 <<< "$deploy_out")" "deploy.sh ends with OK"
assert_log_contains "$SSH_LOG" "tar -C '/tmp/swarm-example-nfs-browser' -xf -" "uploads compose and nginx.conf"
assert_log_contains "$SSH_LOG" "NFS_SERVER_PRIVATE_IP='10.0.0.10' NFS_EXPORT_PATH='/srv/nfs/docker-data' NGINX_PORT='8080' docker stack deploy -c docker-compose.yml 'nfs-browser'" "deploys stack with NFS env"

# --- Test 2: inspect-stack.sh runs stack services and stack ps, prints OK ---
: > "$SSH_LOG"
inspect_stack_out="$("${EXAMPLE_DIR}/inspect-stack.sh" \
  --host=203.0.113.10 \
  --ssh_private_key="$KEY_FILE")"

assert_eq "OK" "$(tail -n 1 <<< "$inspect_stack_out")" "inspect-stack.sh ends with OK"
assert_log_contains "$SSH_LOG" "docker stack services 'nfs-browser'" "lists stack services"
assert_log_contains "$SSH_LOG" "docker stack ps --no-trunc 'nfs-browser'" "lists stack tasks"

# --- Test 3: add-file.sh writes inline content and local file via NFS volume ---
: > "$SSH_LOG"
: > "$STDIN_LOG"
add_out="$("${EXAMPLE_DIR}/add-file.sh" \
  --host=203.0.113.10 \
  --nfs_server_private_ip=10.0.0.10 \
  --ssh_private_key="$KEY_FILE" \
  --filename=hello.txt \
  --content="Hello from Swarm")"

assert_eq "OK" "$(tail -n 1 <<< "$add_out")" "add-file.sh ends with OK"
assert_log_contains "$SSH_LOG" '"volume-opt=o=addr=10.0.0.10,rw,nfsvers=4.1,hard,sec=sys,noatime"' "CSV-quotes NFS mount options"
assert_log_contains "$SSH_LOG" "tee '/mnt/nfs-test/hello.txt'" "writes target filename to NFS mount"
assert_log_contains "$STDIN_LOG" "Hello from Swarm" "pipes inline content"

: > "$STDIN_LOG"
"${EXAMPLE_DIR}/add-file.sh" \
  --host=203.0.113.10 \
  --nfs_server_private_ip=10.0.0.10 \
  --ssh_private_key="$KEY_FILE" \
  --filename=uploaded.txt \
  --local_file="$SAMPLE_LOCAL_FILE" >/dev/null
assert_log_contains "$STDIN_LOG" "uploaded local content" "pipes local file content"

# --- Test 4: inspect-files.sh checks all nodes and fails when expected file missing ---
: > "$SSH_LOG"
inspect_files_out="$("${EXAMPLE_DIR}/inspect-files.sh" \
  --ssh_private_key="$KEY_FILE" \
  --node_1_public_ip=203.0.113.10 \
  --node_2_public_ip=203.0.113.11 \
  --node_3_public_ip=203.0.113.12 \
  --expected_file=hello.txt)"

assert_eq "OK" "$(tail -n 1 <<< "$inspect_files_out")" "inspect-files.sh ends with OK"
assert_log_contains "$SSH_LOG" "root@203.0.113.12|docker exec 'abc123def456' test -f '/usr/share/nginx/html/hello.txt'" "verifies expected file on node 3"

if MOCK_MISSING_FILE_HOSTS="203.0.113.11" \
  "${EXAMPLE_DIR}/inspect-files.sh" \
  --ssh_private_key="$KEY_FILE" \
  --node_1_public_ip=203.0.113.10 \
  --node_2_public_ip=203.0.113.11 \
  --expected_file=hello.txt >/dev/null 2>&1; then
  printf 'FAIL [missing file on node 2]: expected failure\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

# --- Test 5: remove.sh removes stack and staging dir, prints OK ---
: > "$SSH_LOG"
remove_out="$("${EXAMPLE_DIR}/remove.sh" \
  --host=203.0.113.10 \
  --ssh_private_key="$KEY_FILE")"

assert_eq "OK" "$(tail -n 1 <<< "$remove_out")" "remove.sh ends with OK"
assert_log_contains "$SSH_LOG" "docker stack rm 'nfs-browser'" "removes swarm stack"
assert_log_contains "$SSH_LOG" "rm -rf -- '/tmp/swarm-example-nfs-browser'" "removes remote staging dir"

# --- Test 6: Rejects path traversal in --filename ---
if "${EXAMPLE_DIR}/add-file.sh" \
  --host=203.0.113.10 \
  --nfs_server_private_ip=10.0.0.10 \
  --ssh_private_key="$KEY_FILE" \
  --filename="../escape.txt" 2>/dev/null; then
  printf 'FAIL [path traversal filename]: expected failure\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

printf 'PASS: all %d assertions succeeded.\n' "$tests_passed"
