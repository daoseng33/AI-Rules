#!/usr/bin/env bash
# Tests hooks/commit-msg through real `git commit`, with the hook installed by
# this system's install script into a throwaway HOME. Nothing outside the temp
# directory is read or written: not the real ~/.gitconfig, ~/.claude or
# ~/.codex.
#
# Usage: hooks/tests/commit-msg-test.sh
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT

export HOME="${WORK_DIR}/home"
export GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME="Test" GIT_AUTHOR_EMAIL="test@example.com"
export GIT_COMMITTER_NAME="Test" GIT_COMMITTER_EMAIL="test@example.com"
export GIT_EDITOR=true
unset GIT_CONFIG_GLOBAL XDG_CONFIG_HOME CLAUDE_CONFIG_DIR CODEX_HOME
# Run from inside a git hook, these would point every git command below at
# the real repository.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_PREFIX
mkdir -p "${HOME}"

readonly HOOK_NAME="ai-rules-verified"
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

# The session running this suite may itself be an agent session, so every case
# sets or clears the markers explicitly.
as_agent() { env -u AI_RULES_PRECHECK AI_AGENT="test-agent" CLAUDECODE="1" "$@"; }
as_human() { env -u AI_AGENT -u CLAUDECODE -u CODEX_THREAD_ID "$@"; }
with_only_ai_agent() { as_human env AI_AGENT="test-agent" "$@"; }
with_only_claudecode() { as_human env CLAUDECODE="1" "$@"; }
with_only_codex() { as_human env CODEX_THREAD_ID="test-thread" "$@"; }
# How hooks/claude-commit-precheck.py runs commit-msg before the commit.
as_precheck() { env AI_AGENT="test-agent" CLAUDECODE="1" AI_RULES_PRECHECK="1" "$@"; }

# commit <who> <message> [git commit args...]: stages a new change and commits
# it with the message. Sets `status` and `output` (stdout and stderr).
change=0
commit() {
  local who="$1" message="$2"
  shift 2
  change=$((change + 1))
  echo "${change}" >"change-${change}.txt"
  git add -A
  printf '%s\n' "${message}" >"${WORK_DIR}/message"
  status=0
  output="$("${who}" git commit -q -F "${WORK_DIR}/message" "$@" 2>&1)" || status=$?
  if [[ "${status}" -ne 0 ]]; then
    git reset -q
    rm -f "change-${change}.txt"
  fi
}

passes() {
  local name="$1"
  shift
  cases=$((cases + 1))
  commit "$@"
  [[ "${status}" -eq 0 ]] || fail "${name}: expected the commit to pass" "${output}"
}

blocks() {
  local name="$1" expected="$2"
  shift 2
  cases=$((cases + 1))
  commit "$@"
  if [[ "${status}" -eq 0 ]]; then
    fail "${name}: expected the commit to be blocked"
  elif [[ "${output}" != *"${expected}"* ]]; then
    fail "${name}: expected the message to contain '${expected}'" "${output}"
  fi
}

check() {
  local name="$1"
  shift
  cases=$((cases + 1))
  output="$("$@" 2>&1)" || fail "${name}" "${output}"
}

# --- Install -----------------------------------------------------------------

if ! git -c hook.probe.event=commit-msg -c hook.probe.command=true \
  -C "${REPO_DIR}" hook list commit-msg >/dev/null 2>&1; then
  echo "FAIL: $(git --version) does not run config-based hooks (needs 2.54 or later)."
  exit 1
fi

# Git Bash's OSTYPE is cygwin from Git for Windows 2.54 on, and msys before.
on_windows() { [[ "${OSTYPE}" == msys* || "${OSTYPE}" == cygwin* ]]; }

install() {
  if on_windows; then
    USERPROFILE="$(cygpath -w "${HOME}")" powershell.exe -NoProfile -ExecutionPolicy Bypass \
      -File "$(cygpath -w "${REPO_DIR}/scripts/install-windows.ps1")"
  else
    "${REPO_DIR}/scripts/install-macos.sh"
  fi
}

install >/dev/null
install >/dev/null
check "installing twice leaves one event entry" \
  test "$(git config --global --get-all "hook.${HOOK_NAME}.event")" = "commit-msg"
check "the installed hook is executable" test -x "${HOME}/.ai-rules/hooks/commit-msg"

git init -q "${WORK_DIR}/repo"
cd "${WORK_DIR}/repo"
as_human git commit -q --allow-empty -m "root"

# --- Who is held to the stamp --------------------------------------------------

passes "a commit by hand needs no stamp" as_human "feat: by hand"
blocks "an agent commit with no stamp" "has no 'Verified:' trailer" as_agent "feat: no stamp"
blocks "the message names the line to add" "Verified: tests, run" as_agent "feat: no stamp"
blocks "AI_AGENT alone marks an agent session" "has no 'Verified:' trailer" with_only_ai_agent "feat: no stamp"
blocks "CLAUDECODE alone marks an agent session" "has no 'Verified:' trailer" with_only_claudecode "feat: no stamp"
blocks "CODEX_THREAD_ID alone marks an agent session" "has no 'Verified:' trailer" with_only_codex "feat: no stamp"
passes "a stamped Codex commit" with_only_codex $'feat: from codex\n\nVerified: tests'

# --- Stamps that pass --------------------------------------------------------

passes "one step" as_agent $'feat: a\n\nVerified: tests'
passes "several steps" as_agent $'feat: b\n\n- a bullet\n\nVerified: tests, build, run, review'
passes "stamp before another trailer" as_agent $'feat: c\n\nVerified: run\n'"${CO_AUTHOR}"
passes "stamp after another trailer" as_agent $'feat: d\n\n'"${CO_AUTHOR}"$'\nVerified: run'
passes "none with a reason" as_agent $'docs: e\n\nVerified: none (docs only)'
passes "a --- line in the body" as_agent $'feat: f\n\nbefore\n---\nafter\n\nVerified: tests'
passes "comment lines after the stamp" as_agent $'feat: g\n\nVerified: tests\n# a comment' --cleanup=strip
passes "an autosquash commit" as_agent "fixup! feat: a"
# `-v -e` puts the diff under a scissors line in the message file; the stamp
# above it must still read as the last block.
passes "a stamp above the commit -v diff" as_agent $'feat: v\n\nVerified: tests' -v -e

# --- Stamps that are blocked -------------------------------------------------

blocks "an unknown step" "'yes' is not one of" as_agent $'feat: h\n\nVerified: yes'
blocks "one unknown step among known ones" "'lint' is not one of" as_agent $'feat: h\n\nVerified: tests, lint'
blocks "none without a reason" "needs its reason" as_agent $'feat: i\n\nVerified: none'
blocks "none with an empty reason" "needs its reason" as_agent $'feat: i\n\nVerified: none ()'
blocks "an empty stamp" "Verified:" as_agent $'feat: j\n\nVerified:'
blocks "no space after the colon" "on one line as" as_agent $'feat: k\n\nVerified:tests'
blocks "a lowercase key" "has no 'Verified:' trailer" as_agent $'feat: l\n\nverified: tests'
blocks "a stamp outside the last block" "has no 'Verified:' trailer" as_agent $'feat: m\n\nVerified: tests\n\nmore body text'
blocks "two stamps" "more than one" as_agent $'feat: n\n\nVerified: tests\nVerified: run'
blocks "a trailing comma" "ends with a comma" as_agent $'feat: s\n\nVerified: tests,'
blocks "a leading comma" "is not one of" as_agent $'feat: s\n\nVerified: , tests'
blocks "a stamp under the bullets with no blank line" "after a blank line" as_agent $'feat: t\n\n- one\n- two\n- three\nVerified: tests'

# --- A change to what people see needs run -----------------------------------

# commit_file <who> <path> <content> <message> [git commit args...]: like
# commit, but writes <content> to <path>, or deletes <path> when <content> is
# empty. A blocked commit leaves the tree as it was.
commit_file() {
  local who="$1" path="$2" content="$3" message="$4"
  shift 4
  if [[ -n "${content}" ]]; then
    mkdir -p "$(dirname "${path}")"
    printf '%s\n' "${content}" >"${path}"
  else
    rm -f "${path}"
  fi
  git add -A
  printf '%s\n' "${message}" >"${WORK_DIR}/message"
  status=0
  output="$("${who}" git commit -q -F "${WORK_DIR}/message" "$@" 2>&1)" || status=$?
  if [[ "${status}" -ne 0 ]]; then
    git reset -q --hard
    git clean -fdq
  fi
}

file_passes() {
  local name="$1"
  shift
  cases=$((cases + 1))
  commit_file "$@"
  [[ "${status}" -eq 0 ]] || fail "${name}: expected the commit to pass" "${output}"
}

file_blocks() {
  local name="$1" expected="$2"
  shift 2
  cases=$((cases + 1))
  commit_file "$@"
  if [[ "${status}" -eq 0 ]]; then
    fail "${name}: expected the commit to be blocked"
  elif [[ "${output}" != *"${expected}"* ]]; then
    fail "${name}: expected the message to contain '${expected}'" "${output}"
  fi
}

readonly SEEN="changes what people see"
file_blocks "a component change with tests and build only" "${SEEN}" \
  as_agent web/home.tsx "<p/>" $'feat: u1\n\nVerified: tests, build, review'
file_blocks "the message lists the interface file" "web/list.tsx" \
  as_agent web/list.tsx "<p/>" $'feat: u2\n\nVerified: tests'
file_blocks "the message names the fix" "look at the change" \
  as_agent web/list.tsx "<p/>" $'feat: u2\n\nVerified: tests'
file_passes "a component change with run" \
  as_agent web/home.tsx "<p/>" $'feat: u3\n\nVerified: tests, run'
file_passes "a component change that says why it could not run" \
  as_agent web/home.tsx "<div/>" $'feat: u4\n\nVerified: tests, no run (needs a physical device)'
file_passes "a component change with none and a reason" \
  as_agent web/home.tsx "<span/>" $'feat: u5\n\nVerified: none (copy fix seen by the owner)'
file_blocks "deleting a component without run" "${SEEN}" \
  as_agent web/home.tsx "" $'feat: u6\n\nVerified: tests'
file_blocks "a stylesheet change" "${SEEN}" \
  as_agent web/site.css "a { color: red }" $'feat: u7\n\nVerified: build'
file_blocks "an Android layout" "${SEEN}" \
  as_agent app/src/main/res/layout/main.xml "<LinearLayout/>" $'feat: u8\n\nVerified: build'
file_blocks "Swift that imports SwiftUI" "${SEEN}" \
  as_agent App/HomeView.swift "import SwiftUI" $'feat: u9\n\nVerified: tests'
file_blocks "a path with non-ASCII characters" "首頁.tsx" \
  as_agent 網頁/首頁.tsx "<p/>" $'feat: u10\n\nVerified: tests'
file_passes "Swift with no UI import" \
  as_agent App/Model.swift "import Foundation" $'feat: u11\n\nVerified: tests'
file_passes "a component test file" \
  as_agent web/home.test.tsx "test()" $'test: u12\n\nVerified: tests'
file_passes "a non-interface source file" \
  as_agent web/util.ts "export {}" $'feat: u13\n\nVerified: tests'
file_passes "a component change made by hand" \
  as_human web/hand.tsx "<p/>" "feat: by hand"
file_passes "the pre-check leaves the staged files to the real commit" \
  as_precheck web/pre.tsx "<p/>" $'feat: u14\n\nVerified: tests'
file_blocks "a component in a folder named like a test" "${SEEN}" \
  as_agent my.test.app/Home.tsx "<p/>" $'feat: v1\n\nVerified: tests'
file_passes "a test folder at the root" \
  as_agent __tests__/Home.tsx "test()" $'test: v2\n\nVerified: tests'
# Git Bash stores another character for the colon, so Git sees a different path.
if ! on_windows; then
  file_blocks "a path that starts with a number and a colon" "1:x.swift" \
    as_agent 1:x.swift "import SwiftUI" $'feat: v3\n\nVerified: tests'
fi
file_blocks "Swift with an attribute on the import" "${SEEN}" \
  as_agent App/A.swift "@preconcurrency import SwiftUI" $'feat: v4\n\nVerified: tests'
file_blocks "Swift with an indented import under #if" "${SEEN}" \
  as_agent App/B.swift $'#if canImport(UIKit)\n  import UIKit\n#endif' $'feat: v5\n\nVerified: tests'
file_blocks "Swift with an access-level, kind import" "${SEEN}" \
  as_agent App/C.swift "public import struct SwiftUI.Color" $'feat: v6\n\nVerified: tests'
file_passes "Swift importing a module named like UIKit" \
  as_agent App/D.swift "import UIKitExtras" $'feat: v7\n\nVerified: tests'
file_blocks "Kotlin with Compose UI" "${SEEN}" \
  as_agent app/Screen.kt "import androidx.compose.material3.Text" $'feat: v8\n\nVerified: tests'
file_passes "Kotlin with only Compose runtime" \
  as_agent app/Vm.kt "import androidx.compose.runtime.mutableStateOf" $'feat: v9\n\nVerified: tests'
file_blocks "Dart with Flutter widgets in double quotes" "${SEEN}" \
  as_agent lib/page.dart 'import "package:flutter/material.dart";' $'feat: v10\n\nVerified: tests'
file_passes "Dart with only Flutter foundation" \
  as_agent lib/model.dart "import 'package:flutter/foundation.dart';" $'feat: v11\n\nVerified: tests'
file_passes "add a SwiftUI view with run" \
  as_agent App/View.swift "import SwiftUI" $'feat: v12\n\nVerified: run'
file_blocks "dropping the SwiftUI import" "App/View.swift" \
  as_agent App/View.swift "import Foundation" $'feat: v13\n\nVerified: tests'
file_blocks "deleting a SwiftUI view" "App/View.swift" \
  as_agent App/View.swift "" $'feat: v14\n\nVerified: tests'
file_blocks "a blank no run reason" "needs its reason" \
  as_agent web/home.tsx "<i/>" $'feat: v15\n\nVerified: tests, no run ( )'

cases=$((cases + 1))
mkdir -p many
for n in 1 2 3 4 5 6 7 8 9 10 11 12; do echo "a{}" >"many/${n}.css"; done
git add -A
status=0
printf '%s\n' $'feat: v16\n\nVerified: tests' >"${WORK_DIR}/message"
output="$(as_agent git commit -q -F "${WORK_DIR}/message" 2>&1)" || status=$?
[[ "${status}" -ne 0 && "${output}" == *"(12)"* && "${output}" == *"and 2 more"* ]] ||
  fail "more than ten interface files are counted and summed up" "${output}"
git reset -q --hard
git clean -fdq

file_blocks "no run without a reason" "needs its reason" \
  as_agent web/home.tsx "<b/>" $'feat: u15\n\nVerified: tests, no run'
file_blocks "no run with a comma in the reason" "no comma" \
  as_agent web/home.tsx "<b/>" $'feat: u16\n\nVerified: tests, no run (needs a device, and a SIM)'
file_blocks "run and no run together" "both 'run' and 'no run'" \
  as_agent web/home.tsx "<b/>" $'feat: u17\n\nVerified: run, no run (no device)'

# `commit -a` and `commit <paths>` commit a temporary index; the check reads it.
echo "<em/>" >web/home.tsx
cases=$((cases + 1))
status=0
printf '%s\n' $'feat: u18\n\nVerified: tests' >"${WORK_DIR}/message"
output="$(as_agent git commit -q -a -F "${WORK_DIR}/message" 2>&1)" || status=$?
[[ "${status}" -ne 0 && "${output}" == *"${SEEN}"* ]] ||
  fail "commit -a of a component change without run is blocked" "${output}"
cases=$((cases + 1))
status=0
output="$(as_agent git commit -q -F "${WORK_DIR}/message" -- web/home.tsx 2>&1)" || status=$?
[[ "${status}" -ne 0 && "${output}" == *"${SEEN}"* ]] ||
  fail "commit <path> of a component change without run is blocked" "${output}"
git checkout -q -- web/home.tsx

cases=$((cases + 1))
git mv web/home.tsx web/start.ts
status=0
output="$(as_agent git commit -q -F "${WORK_DIR}/message" 2>&1)" || status=$?
[[ "${status}" -ne 0 && "${output}" == *"${SEEN}"* ]] ||
  fail "renaming a component to a non-interface file without run is blocked" "${output}"
git reset -q --hard

# The first commit of a repository has no HEAD to compare with.
cases=$((cases + 1))
git init -q "${WORK_DIR}/fresh"
echo "<p/>" >"${WORK_DIR}/fresh/a.tsx"
git -C "${WORK_DIR}/fresh" add -A
status=0
output="$(cd "${WORK_DIR}/fresh" && as_agent git commit -q -F "${WORK_DIR}/message" 2>&1)" || status=$?
[[ "${status}" -ne 0 && "${output}" == *"${SEEN}"* ]] ||
  fail "a first commit with a component and no run is blocked" "${output}"

# --- Other ways a commit is made ---------------------------------------------

cases=$((cases + 1))
status=0
output="$(as_agent git commit -q --amend -m "feat: amended without a stamp" 2>&1)" || status=$?
[[ "${status}" -ne 0 ]] || fail "an amend with no stamp is blocked"

git checkout -q -b side HEAD~1
echo side >side.txt
git add -A
as_human git commit -q -m "feat: on a side branch"
git checkout -q -

check "a merge commit needs no stamp" as_agent git merge -q --no-ff -m "Merge side" side

git checkout -q -b topic HEAD~2
echo topic >topic.txt
git add -A
as_human git commit -q -m "feat: made before the rule"
check "a rebase with reword is not trapped" \
  as_agent env GIT_SEQUENCE_EDITOR="sed -i.bak 1s/^pick/reword/" git rebase -q -i HEAD~1
check "a revert is not trapped" as_agent git revert --no-edit HEAD
check "a cherry-pick is not trapped" as_agent git cherry-pick side
git checkout -q -

# A cherry-pick that stops on a conflict runs the hook when it continues.
echo base >clash.txt
git add -A
as_human git commit -q -m "feat: base of the clash"
git checkout -q -b clash
echo theirs >clash.txt
git add -A
as_human git commit -q -m "feat: made before the rule, will conflict"
git checkout -q -
echo ours >clash.txt
git add -A
as_human git commit -q -m "feat: our side of the clash"
as_agent git cherry-pick clash >/dev/null 2>&1 || true
echo resolved >clash.txt
git add -A
check "a cherry-pick continued after a conflict is not trapped" as_agent git cherry-pick --continue

# --- Beside a repo's own hook, and switched off ------------------------------

cat >.git/hooks/commit-msg <<'EOF'
#!/bin/sh
echo ran >"$(git rev-parse --git-dir)/own-hook-ran"
EOF
chmod +x .git/hooks/commit-msg
passes "a stamped commit in a repo with its own hook" as_agent $'feat: o\n\nVerified: tests'
check "the repo's own commit-msg hook still runs" test -f .git/own-hook-ran
blocks "the stamp is still required beside the repo's own hook" "has no 'Verified:' trailer" as_agent "feat: p"
rm .git/hooks/commit-msg

git config "hook.${HOOK_NAME}.enabled" false
passes "switched off in one repo" as_agent "feat: q"
git config --unset "hook.${HOOK_NAME}.enabled"

# --- A clone with no hook file -----------------------------------------------

# A link to the clone (a junction on Windows): `rm` removes the link itself.
rm "${HOME}/.ai-rules"
mkdir "${HOME}/.ai-rules"
passes "a missing hook file lets the commit through" as_agent "feat: r"
cases=$((cases + 1))
[[ "${output}" == *"is missing"* ]] || fail "a missing hook file is said on stderr" "${output}"

echo "${cases} cases, ${failures} failed"
[[ "${failures}" -eq 0 ]]
