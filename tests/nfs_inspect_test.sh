#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Unit and mocked-SSH integration tests for inspect-nfs.sh and
# scripts/subs/nfs-inspect/*.sh.
#
# Example usage:
#   ./tests/nfs_inspect_test.sh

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
  *"systemctl is-active"*)
    echo "${MOCK_SERVICE_STATE:-active}"
    ;;
  *"nfsconf --get nfsd vers3"*)
    echo "${MOCK_VERS3:-n}"
    ;;
  *"nfsconf --get nfsd vers4.1"*)
    echo "${MOCK_VERS41:-y}"
    ;;
  *"nfsconf --get nfsd vers4"*)
    echo "${MOCK_VERS4:-y}"
    ;;
  *"stat -c '%U:%G %a'"*)
    echo "${MOCK_DIR_STAT:-nobody:nogroup 755}"
    ;;
  *"exportfs -v"*)
    printf '%s\n' "${MOCK_EXPORTS:-/srv/nfs/docker-data 10.0.0.10(sync,wdelay,hide,no_subtree_check,sec=sys,rw,secure,root_squash,no_all_squash)}"
    ;;
  *"ss -tlnH"*)
    echo "${MOCK_LISTEN:-LISTEN 0 64 0.0.0.0:2049 0.0.0.0:*}"
    ;;
  *"ufw status"*)
    echo "Status: inactive"
    ;;
  *"/dev/tcp/"*)
    if [[ ",${MOCK_UNREACHABLE_CLIENTS:-}," == *",${target#*@},"* ]]; then
      exit 1
    fi
    ;;
esac

exit 0
EOF
chmod +x "${MOCK_BIN}/ssh"

export PATH="${MOCK_BIN}:${PATH}"
export MOCK_SSH_LOG="$SSH_LOG"

tests_passed=0

# --- Test 1: Healthy NFS server and 3 clients pass ---
: > "$SSH_LOG"
"${REPO_ROOT}/inspect-nfs.sh" \
  --ssh_private_key="$KEY_FILE" \
  --node_1_public_ip=203.0.113.10 \
  --node_1_private_ip=10.0.0.10 \
  --node_2_public_ip=203.0.113.11 \
  --node_2_private_ip=10.0.0.11 \
  --node_3_public_ip=203.0.113.12 \
  --node_3_private_ip=10.0.0.12 >/dev/null
tests_passed=$((tests_passed + 1))

# --- Test 2: NFSv3 enabled fails server inspection ---
if MOCK_VERS3="y" \
  "${REPO_ROOT}/inspect-nfs.sh" \
  --ssh_private_key="$KEY_FILE" \
  --node_1_public_ip=203.0.113.10 \
  --node_1_private_ip=10.0.0.10 >/dev/null 2>&1; then
  printf 'FAIL [vers3 enabled]: expected inspection failure\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

# --- Test 3: no_root_squash fails server inspection ---
if MOCK_EXPORTS="/srv/nfs/docker-data 10.0.0.10(rw,sync,no_root_squash,sec=sys)" \
  "${REPO_ROOT}/inspect-nfs.sh" \
  --ssh_private_key="$KEY_FILE" \
  --node_1_public_ip=203.0.113.10 \
  --node_1_private_ip=10.0.0.10 >/dev/null 2>&1; then
  printf 'FAIL [no_root_squash]: expected inspection failure\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

# --- Test 4: Unreachable port 2049 on node 2 still inspects node 3 before failing ---
: > "$SSH_LOG"
if MOCK_UNREACHABLE_CLIENTS="203.0.113.11" \
  "${REPO_ROOT}/inspect-nfs.sh" \
  --ssh_private_key="$KEY_FILE" \
  --node_1_public_ip=203.0.113.10 \
  --node_1_private_ip=10.0.0.10 \
  --node_2_public_ip=203.0.113.11 \
  --node_2_private_ip=10.0.0.11 \
  --node_3_public_ip=203.0.113.12 \
  --node_3_private_ip=10.0.0.12 >/dev/null 2>&1; then
  printf 'FAIL [unreachable client]: expected inspection failure\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

if ! grep -Fq "root@203.0.113.12|" "$SSH_LOG"; then
  printf 'FAIL [inspects all nodes]: node 3 was skipped after node 2 failure\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

printf 'PASS: all %d assertions succeeded.\n' "$tests_passed"
