#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
#
# Unit and mocked-CLI tests for global setup-ansible.sh and scripts/subs/ansible/*.sh.
# Uses isolated temporary HOME and mocked uv/curl binaries (no network or host changes).
#
# Example usage:
#   ./tests/setup_ansible_test.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

MOCK_BIN="${TMP_DIR}/bin"
MOCK_UV_TEMPLATE="${TMP_DIR}/mock_uv"
CMD_LOG="${TMP_DIR}/cmd.log"

mkdir -p "$MOCK_BIN"

cat > "$MOCK_UV_TEMPLATE" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

printf 'uv %s\n' "$*" >> "$MOCK_CMD_LOG"

if [[ "${1:-}" == "--version" ]]; then
  echo "uv 0.13.14-mock"
  exit 0
fi

if [[ "${1:-}" == "tool" && "${2:-}" == "install" ]]; then
  mkdir -p "${HOME}/.local/bin"
  pkg="${!#}"

  if [[ "$pkg" == "ansible-core" ]]; then
    for bin_name in ansible ansible-playbook; do
      cat > "${HOME}/.local/bin/${bin_name}" <<TOOL
#!/usr/bin/env bash
printf '%s %s\n' "${bin_name}" "\$*" >> "\$MOCK_CMD_LOG"
echo "${bin_name} [core 2.18.0]"
TOOL
      chmod +x "${HOME}/.local/bin/${bin_name}"
    done

    cat > "${HOME}/.local/bin/ansible-galaxy" <<'GALAXY'
#!/usr/bin/env bash
printf 'ansible-galaxy %s\n' "$*" >> "$MOCK_CMD_LOG"
if [[ "${2:-}" == "list" ]]; then
  printf '%s\n' "${MOCK_COLLECTIONS_LIST:-$'Collection        Version\n----------------- -------\ncommunity.docker  4.3.0\nansible.posix     2.0.0\ncommunity.general 10.3.0'}"
fi
GALAXY
    chmod +x "${HOME}/.local/bin/ansible-galaxy"
  fi

  if [[ "$pkg" == "ansible-lint" ]]; then
    cat > "${HOME}/.local/bin/ansible-lint" <<'LINT'
#!/usr/bin/env bash
printf 'ansible-lint %s\n' "$*" >> "$MOCK_CMD_LOG"
echo "ansible-lint 25.1.0"
LINT
    chmod +x "${HOME}/.local/bin/ansible-lint"
  fi
  exit 0
fi

exit 0
EOF
chmod +x "$MOCK_UV_TEMPLATE"

cat > "${MOCK_BIN}/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

printf 'curl %s\n' "$*" >> "$MOCK_CMD_LOG"
cat <<INSTALLER
mkdir -p "\$HOME/.local/bin"
cp "${MOCK_UV_TEMPLATE}" "\$HOME/.local/bin/uv"
chmod +x "\$HOME/.local/bin/uv"
INSTALLER
EOF
chmod +x "${MOCK_BIN}/curl"

export MOCK_CMD_LOG="$CMD_LOG"
export MOCK_UV_TEMPLATE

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
  if ! grep -Fq -- "$pattern" "$CMD_LOG"; then
    printf 'FAIL [%s]: pattern not found in log: %s\n' "$label" "$pattern" >&2
    cat "$CMD_LOG" >&2
    exit 1
  fi
  tests_passed=$((tests_passed + 1))
}

assert_log_not_contains() {
  local pattern="$1"
  local label="$2"
  if grep -Fq -- "$pattern" "$CMD_LOG"; then
    printf 'FAIL [%s]: unexpected pattern found in log: %s\n' "$label" "$pattern" >&2
    cat "$CMD_LOG" >&2
    exit 1
  fi
  tests_passed=$((tests_passed + 1))
}

# --- Test 1: Fresh install (uv missing) installs uv, ansible-core, ansible-lint, collections ---
: > "$CMD_LOG"
fake_home="${TMP_DIR}/home_fresh"
mkdir -p "$fake_home"

out_fresh="$(HOME="$fake_home" PATH="${MOCK_BIN}:/usr/bin:/bin" "${REPO_ROOT}/setup-ansible.sh")"

assert_eq "OK" "$(tail -n 1 <<< "$out_fresh")" "fresh setup-ansible.sh ends with OK"
assert_log_contains "curl -LsSf https://astral.sh/uv/install.sh" "installs uv when missing"
assert_log_contains "uv tool install ansible-core" "installs ansible-core globally"
assert_log_contains "uv tool install ansible-lint" "installs ansible-lint globally"
assert_log_contains "ansible-galaxy collection install -r ${REPO_ROOT}/ansible/requirements.yml" "installs global Galaxy collections"

# --- Test 2: Re-run when already installed skips curl and uv tool install ---
: > "$CMD_LOG"
out_rerun="$(HOME="$fake_home" PATH="${MOCK_BIN}:/usr/bin:/bin" "${REPO_ROOT}/setup-ansible.sh")"

assert_eq "OK" "$(tail -n 1 <<< "$out_rerun")" "re-run ends with OK"
assert_log_not_contains "curl -LsSf" "skips uv install on re-run"
assert_log_not_contains "uv tool install" "skips tool install when already installed"

# --- Test 3: --upgrade upgrades both tools and force-reinstalls collections ---
: > "$CMD_LOG"
HOME="$fake_home" PATH="${MOCK_BIN}:/usr/bin:/bin" "${REPO_ROOT}/setup-ansible.sh" --upgrade >/dev/null

assert_log_contains "uv tool install --upgrade ansible-core" "upgrades ansible-core"
assert_log_contains "uv tool install --upgrade ansible-lint" "upgrades ansible-lint"
assert_log_contains "ansible-galaxy collection install -r ${REPO_ROOT}/ansible/requirements.yml --force" "force-reinstalls collections"

# --- Test 4: Missing required collection fails verification ---
if MOCK_COLLECTIONS_LIST=$'Collection        Version\n----------------- -------\ncommunity.docker  4.3.0' \
   HOME="$fake_home" PATH="${MOCK_BIN}:/usr/bin:/bin" "${REPO_ROOT}/setup-ansible.sh" >/dev/null 2>&1; then
  printf 'FAIL [missing collection]: expected verification failure\n' >&2
  exit 1
fi
tests_passed=$((tests_passed + 1))

printf 'PASS: all %d assertions succeeded.\n' "$tests_passed"
