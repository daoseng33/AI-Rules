#!/usr/bin/env bash
# Tests hooks/claude-commit-precheck.py by feeding it Claude Code PreToolUse
# events, as Claude Code does, against a throwaway repository. Nothing
# outside the temp directory is read or written.
#
# Usage: hooks/tests/claude-commit-precheck-test.sh
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
PRECHECK="${REPO_DIR}/hooks/claude-commit-precheck.py"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT

export HOME="${WORK_DIR}/home"
export GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME="Test" GIT_AUTHOR_EMAIL="test@example.com"
export GIT_COMMITTER_NAME="Test" GIT_COMMITTER_EMAIL="test@example.com"
unset GIT_CONFIG_GLOBAL XDG_CONFIG_HOME
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_PREFIX
mkdir -p "${HOME}"

readonly CO_AUTHOR="Co-Authored-By: Some Agent <agent@example.com>"
failures=0
cases=0

fail() {
  failures=$((failures + 1))
  echo "FAIL: $1"
  if [[ -n "${2:-}" ]]; then
    printf '      %s\n' "${2//$'\n'/$'\n      '}"
  fi
}

# run_precheck <cwd> <command> [tool_name]: sets `status` and `output`.
run_precheck() {
  local event
  event="$(python3 -c 'import json, sys; print(json.dumps({"tool_name": sys.argv[3], "cwd": sys.argv[1], "tool_input": {"command": sys.argv[2]}}))' \
    "$1" "$2" "${3:-Bash}")"
  status=0
  output="$(printf '%s' "${event}" | env -u CLAUDECODE -u AI_AGENT -u CODEX_THREAD_ID "${PRECHECK}" 2>/dev/null)" || status=$?
}

denies() {
  local name="$1" expected="$2" command="$3" cwd="${4:-${WORK_DIR}/repo}"
  cases=$((cases + 1))
  run_precheck "${cwd}" "${command}"
  if [[ "${status}" -ne 0 ]]; then
    fail "${name}: the hook exited ${status}" "${output}"
  elif [[ "${output}" != *'"permissionDecision": "deny"'* ]]; then
    fail "${name}: expected a deny" "${output}"
  elif [[ "${output}" != *"${expected}"* ]]; then
    fail "${name}: expected the reason to contain '${expected}'" "${output}"
  elif [[ "${output}" == *"updatedInput"* ]]; then
    fail "${name}: the hook must never change the command" "${output}"
  fi
}

allows() {
  local name="$1" command="$2" cwd="${3:-${WORK_DIR}/repo}" tool="${4:-Bash}"
  cases=$((cases + 1))
  run_precheck "${cwd}" "${command}" "${tool}"
  if [[ "${status}" -ne 0 || -n "${output}" ]]; then
    fail "${name}: expected no decision (exit 0, no output); got exit ${status}" "${output}"
  fi
}

# The commit-msg hook as scripts/install-macos.sh installs it; the pre-check
# only checks where git would run it.
git config --global hook.ai-rules-verified.event commit-msg
git config --global hook.ai-rules-verified.command true
git init -q "${WORK_DIR}/repo"
git -C "${WORK_DIR}/repo" commit -q --allow-empty -m "root"
mkdir -p "${WORK_DIR}/elsewhere"

# --- Messages it reads and rejects -------------------------------------------

denies "a heredoc message with no stamp" "has no 'Verified:' trailer" \
  $'git commit -m "$(cat <<\'EOF\'\nfeat: no stamp\n\n- a bullet\nEOF\n)"'
denies "a blank line between the stamp and Co-Authored-By" "has no 'Verified:' trailer" \
  $'git commit -m "$(cat <<\'EOF\'\nfeat: split trailers\n\nVerified: tests\n\n'"${CO_AUTHOR}"$'\nEOF\n)"'
denies "the stamp and the co-author as separate -m paragraphs" "has no 'Verified:' trailer" \
  "git commit -m 'feat: x' -m 'Verified: tests' -m '${CO_AUTHOR}'"
denies "a plain -m with no stamp" "has no 'Verified:' trailer" 'git commit -m "feat: plain"'
denies "through rtk" "has no 'Verified:' trailer" 'rtk git commit -m "feat: via rtk"'
denies "-am after cd" "has no 'Verified:' trailer" \
  "cd '${WORK_DIR}/repo' && git add -A && git commit -am 'feat: after cd'" "${WORK_DIR}/elsewhere"
denies "git -C from another folder" "has no 'Verified:' trailer" \
  "git -C '${WORK_DIR}/repo' commit -m 'feat: with -C'" "${WORK_DIR}/elsewhere"
denies "--message=" "has no 'Verified:' trailer" "git commit --message='feat: long form'"
denies "-F - with a heredoc" "has no 'Verified:' trailer" \
  $'git commit -F - <<\'EOF\'\nfeat: from stdin\nEOF'
denies "none without a reason" "needs its reason" \
  $'git commit -m "$(cat <<\'EOF\'\ndocs: x\n\nVerified: none\nEOF\n)"'
denies "the reason names the rules file" "git-conventions.md" 'git commit -m "feat: plain"'
denies "a commit on the line after another command" "has no 'Verified:' trailer" \
  $'git add -A\ngit commit -m "feat: next line"'
denies "a quoted heredoc holding a dollar sign" "has no 'Verified:' trailer" \
  $'git commit -m "$(cat <<\'EOF\'\nfeat: cost $5\nEOF\n)"'

# --- Messages it lets through ------------------------------------------------

allows "a heredoc with the stamp beside Co-Authored-By" \
  $'git commit -m "$(cat <<\'EOF\'\nfeat: good\n\n- a bullet\n\nVerified: tests, run\n'"${CO_AUTHOR}"$'\nEOF\n)"'
allows "-m paragraphs ending in one trailer block" \
  "git commit -m 'feat: x' -m \"Verified: tests"$'\n'"${CO_AUTHOR}\""
allows "a stamp on a continued line" \
  $'git commit -m "feat: x" \\\n  -m "Verified: tests"'
allows "a stamp added with --trailer" "git commit -m 'feat: x' --trailer 'Verified: tests'"
allows "-em, which opens the editor" "git commit -em 'wip'"
allows "a heredoc that feeds another command" \
  $'cat <<\'EOF\' > notes.txt && git commit -F -\nfeat: not the message\nEOF'
allows "a directory change through pushd" "pushd . && git commit -m 'feat: x'"
allows "a commit inside a subshell" "(cd . && git commit -m 'feat: x')"
allows "-F - with a stamped heredoc" $'git commit -F - <<\'EOF\'\nfeat: s\n\nVerified: build\nEOF'
allows "an editor commit" "git commit"
allows "an amend that keeps its message" "git commit --amend --no-edit"
allows "a message file" "git commit -F msg.txt"
allows "a fixup" "git commit --fixup HEAD"
allows "a message built from a variable" 'git commit -m "feat: $NAME"'
allows "an unquoted heredoc (the shell expands it)" \
  $'git commit -m "$(cat <<EOF\nfeat: $X\nEOF\n)"'
allows "a command that only mentions git commit" "echo 'git commit -m nothing'"
allows "a git command that is not a commit" "git log --oneline -1"
allows "two commits in one call" "git commit -m 'feat: a' && git commit -m 'feat: b'"
allows "outside any repository" "git commit -m 'feat: x'" "${WORK_DIR}/elsewhere"
allows "a tool that is not Bash" "git commit -m 'feat: x'" "${WORK_DIR}/repo" "Write"

# The index at plan time may not be the one committed (`git add x && git
# commit`, `commit -a`), so a staged interface file is left to commit-msg at
# commit time.
mkdir -p "${WORK_DIR}/repo/web"
echo "<p/>" >"${WORK_DIR}/repo/web/home.tsx"
git -C "${WORK_DIR}/repo" add web/home.tsx
allows "a staged interface file with no run" \
  $'git commit -m "$(cat <<\'EOF\'\nfeat: ui\n\nVerified: tests\nEOF\n)"'
git -C "${WORK_DIR}/repo" reset -q
rm -r "${WORK_DIR}/repo/web"

echo theirs >"${WORK_DIR}/repo/MERGE_MSG"
touch "${WORK_DIR}/repo/.git/MERGE_HEAD"
allows "during a merge" "git commit -m 'Merge branch side'"
rm "${WORK_DIR}/repo/.git/MERGE_HEAD" "${WORK_DIR}/repo/MERGE_MSG"

git -C "${WORK_DIR}/repo" config hook.ai-rules-verified.enabled false
allows "a repo that switched commit-msg off" "git commit -m 'feat: x'"
git -C "${WORK_DIR}/repo" config --unset hook.ai-rules-verified.enabled

git config --global --remove-section hook.ai-rules-verified
allows "a machine without the commit-msg hook installed" "git commit -m 'feat: x'"

cases=$((cases + 1))
status=0
output="$(printf 'not json' | "${PRECHECK}" 2>&1)" || status=$?
[[ "${status}" -eq 0 && -z "${output}" ]] || fail "unreadable input lets the call through" "${output}"

echo "${cases} cases, ${failures} failed"
[[ "${failures}" -eq 0 ]]
