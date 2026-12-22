#!/usr/bin/env bash
# Tests scripts/install-windows.ps1 under Windows PowerShell 5.1 and
# PowerShell 7, each in a throwaway home. Nothing outside the temp directory
# is written: not the real ~/.gitconfig, ~/.claude or ~/.codex. It needs no
# particular Git version; hooks/tests/commit-msg-test.sh checks that Git runs
# the installed hook.
#
# Usage (from Git Bash): scripts/tests/install-windows-test.sh
set -euo pipefail

if [[ "${OSTYPE}" != msys* && "${OSTYPE}" != cygwin* ]]; then
  echo "FAIL: this suite runs only on Windows, from Git Bash."
  exit 1
fi

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT

export GIT_CONFIG_NOSYSTEM=1
unset GIT_CONFIG_GLOBAL XDG_CONFIG_HOME CLAUDE_CONFIG_DIR CODEX_HOME
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_PREFIX

readonly HOOK_KEY="hook.ai-rules-verified"
# What install-macos.sh writes. One command for both systems.
MACOS_COMMAND="$(sed -n "s/^HOOK_COMMAND='\(.*\)'\$/\1/p" "${REPO_DIR}/scripts/install-macos.sh")"
failures=0
cases=0

check() {
  local name="$1" output
  shift
  cases=$((cases + 1))
  if ! output="$("$@" 2>&1)"; then
    failures=$((failures + 1))
    echo "FAIL: ${name}"
    printf '      %s\n' "${output//$'\n'/$'\n      '}"
  fi
}

same() {
  [[ "$1" == "$2" ]] || {
    printf 'expected: %s\ngot:      %s\n' "$2" "$1"
    return 1
  }
}

# install <powershell> [repo] [profile]: runs the script of that repo (default:
# this one) with that directory as the user's profile (default: ${HOME}).
install() {
  USERPROFILE="$(cygpath -w "${3:-${HOME}}")" "$1" -NoProfile -ExecutionPolicy Bypass \
    -File "$(cygpath -w "${2:-${REPO_DIR}}/scripts/install-windows.ps1")"
}

# says <pass|fail> <text> <command...>: the command passes or fails as named,
# and its output, without the line breaks PowerShell adds, contains the text.
says() {
  local expected="$1" text="$2" result=pass said
  shift 2
  said="$("$@" 2>&1)" || result=fail
  if [[ "${result}" != "${expected}" || "$(tr -d '\r\n ' <<<"${said}")" != *"${text// /}"* ]]; then
    printf 'expected to %s and say: %s\ngot %s:\n%s\n' "${expected}" "${text}" "${result}" "${said}"
    return 1
  fi
}

# A copy of the repo whose script damages the quotes of what it writes.
DAMAGING_REPO="${WORK_DIR}/damaging"
mkdir -p "${DAMAGING_REPO}/scripts"
cp -r "${REPO_DIR}/AGENTS.md" "${REPO_DIR}/CLAUDE.md" "${REPO_DIR}/agents" "${REPO_DIR}/docs" \
  "${REPO_DIR}/hooks" "${DAMAGING_REPO}/"
sed "s/\\\$Value\.Replace([^)]*)/\$Value.Replace('\"', '')/" \
  "${REPO_DIR}/scripts/install-windows.ps1" >"${DAMAGING_REPO}/scripts/install-windows.ps1"

# Git looks in an empty home, the script installs into the profile.
env_home_elsewhere() {
  local HOME="${WORK_DIR}/empty-home"
  mkdir -p "${HOME}"
  install "$1" "${REPO_DIR}" "$2"
}

check "install-macos.sh names a hook command" test -n "${MACOS_COMMAND}"

for shell in powershell.exe pwsh.exe; do
  check "${shell} is available" command -v "${shell}"
  command -v "${shell}" >/dev/null || continue

  export HOME="${WORK_DIR}/${shell}"
  mkdir -p "${HOME}"
  check "${shell}: installs" install "${shell}"
  check "${shell}: installs again" install "${shell}"
  check "${shell}: the hook command is the one install-macos.sh writes" \
    same "$(git config --global --get-all "${HOOK_KEY}.command")" "${MACOS_COMMAND}"
  check "${shell}: installing twice leaves one event entry" \
    same "$(git config --global --get-all "${HOOK_KEY}.event")" "commit-msg"
  check "${shell}: the hook file is reachable and executable" test -x "${HOME}/.ai-rules/hooks/commit-msg"
  check "${shell}: Claude Code imports the rules" \
    same "$(cat "${HOME}/.claude/CLAUDE.md")" "@~/.ai-rules/CLAUDE.md"
  check "${shell}: Codex has the current rules" cmp "${REPO_DIR}/AGENTS.md" "${HOME}/.codex/AGENTS.md"
  for agent in "${REPO_DIR}"/agents/*.md; do
    check "${shell}: $(basename "${agent}") is current" \
      cmp "${agent}" "${HOME}/.claude/agents/$(basename "${agent}")"
  done

  export GIT_CONFIG_GLOBAL="${WORK_DIR}/missing/dir/gitconfig"
  check "${shell}: a git config that cannot be written fails the install" \
    says fail "${HOOK_KEY}.command failed with exit code" install "${shell}"
  unset GIT_CONFIG_GLOBAL

  mkdir -p "${WORK_DIR}/profile-${shell}"
  check "${shell}: warns when Git's home is not the profile" \
    says pass "Git's home directory has no runnable" \
    env_home_elsewhere "${shell}" "${WORK_DIR}/profile-${shell}"

  full_path="${PATH}"
  shell_path="$(command -v "${shell}")"
  PATH="$(cygpath -u "${SYSTEMROOT}")/System32:/usr/bin"
  check "${shell}: warns when git is missing" \
    says pass "git was not found" install "${shell_path}"
  PATH="${full_path}"

  check "${shell}: a damaged value fails the install" \
    says fail "the commit hook was removed" install "${shell}" "${DAMAGING_REPO}"
  check "${shell}: a damaged value leaves no hook behind" \
    same "$(git config --global --get-regexp "^${HOOK_KEY}" || true)" ""
done

echo "${cases} cases, ${failures} failed"
[[ "${failures}" -eq 0 ]]
