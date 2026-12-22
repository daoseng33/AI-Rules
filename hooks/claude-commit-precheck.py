#!/usr/bin/env python3
"""Claude Code PreToolUse hook: checks a `git commit` message before it runs.

hooks/commit-msg is the one validator of the `Verified:` trailer. It runs
only after the commit has started, after a repo's own pre-commit hooks (which
may run a whole test suite). This hook runs the same commit-msg file on the
message while the Bash call is still a plan, and denies the call with that
file's own explanation, so a malformed stamp costs no pre-commit run.

It checks only a message it can read exactly from the command:
`-m`/`--message` values, and a quoted heredoc passed as `-m "$(cat <<'EOF'`
or as `-F -`. Anything else (an editor, `-F <file>`, `--no-edit`, `--fixup`,
a message built from `$(...)` or `$VAR`) is left to commit-msg itself.
It never changes the command, and on anything it cannot read it lets the
call through: commit-msg still runs at commit time.

Registered in ~/.claude/settings.json (see README.md, "Claude Code commit
pre-check").
"""

from __future__ import annotations

import json
import os
import re
import shlex
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

COMMIT_MSG_HOOK = Path(__file__).resolve().parent / "commit-msg"
# The exit code commit-msg uses for a rejected message; any other failure
# (2: bad call, 128: not a repository) is not a verdict on the message.
REJECTED = 1
HOOK_TIMEOUT_SECONDS = 10
# The commit-msg hook's name in git config (written by the install scripts).
HOOK_NAME = "ai-rules-verified"
PLACEHOLDER = "__AI_RULES_HEREDOC_{}__"
STDIN_PLACEHOLDER = "__AI_RULES_STDIN_{}__"

# `-m "$(cat <<'EOF'` ... `EOF` `)"`: Claude Code's usual way to pass a
# multi-line message. Only a quoted delimiter is matched: its body is literal.
INLINE_HEREDOC = re.compile(
    r"\"\$\(\s*cat\s+<<-?\s*(['\"])(?P<delim>\w+)\1[ \t]*\n"
    r"(?P<body>.*?)\n[ \t]*(?P=delim)[ \t]*\n\s*\)\"",
    re.DOTALL,
)
# `<<'EOF'` ... `EOF` fed to stdin, read by `-F -`.
STDIN_HEREDOC = re.compile(
    r"<<-?\s*(['\"])(?P<delim>\w+)\1[ \t]*\n(?P<body>.*?)\n[ \t]*(?P=delim)[ \t]*(?=\n|$)",
    re.DOTALL,
)
# Characters that shlex groups into operator tokens; an unquoted newline ends
# a command as `;` does. Redirections split a command too, which only drops
# the file name from its words.
OPERATOR_CHARS = "();<>|&\n"
# Options that make git commit take its message from somewhere else, or add
# to it beyond what the command shows.
MESSAGE_FROM_ELSEWHERE = {
    "-C", "-c", "--reuse-message", "--reedit-message", "--fixup", "--squash",
    "--no-edit", "-e", "--edit", "-t", "--template", "--trailer",
}
MESSAGE_FROM_ELSEWHERE_PREFIXES = (
    "--fixup=", "--squash=", "--reuse-message=", "--reedit-message=",
    "--template=", "--trailer=",
)
# Commands that change the directory in ways not followed here.
DIRECTORY_CHANGERS = {"cd", "pushd", "popd"}
GIT_OPTIONS_WITH_VALUE = {"-C", "-c", "--git-dir", "--work-tree", "--namespace"}
# Words that may stand before `git` in one command.
WRAPPERS = {"rtk", "command", "env", "nice", "time"}


@dataclass(frozen=True)
class Commit:
    message: str
    repo_dir: Path


def read_commit(command: str, cwd: Path) -> Commit | None:
    """The message and repository of the one `git commit` in the command, or
    None when the message cannot be read exactly from the command text."""
    if not re.search(r"\bgit\b", command) or "commit" not in command:
        return None

    heredocs: list[str] = []

    def keep(match: re.Match[str]) -> str:
        heredocs.append(match.group("body"))
        return PLACEHOLDER.format(len(heredocs) - 1)

    flat = INLINE_HEREDOC.sub(keep, command)
    stdin_bodies: list[str] = []

    def keep_stdin(match: re.Match[str]) -> str:
        stdin_bodies.append(match.group("body"))
        # The body stays tied to the command its `<<` belongs to.
        return " " + STDIN_PLACEHOLDER.format(len(stdin_bodies) - 1) + "\n"

    flat = STDIN_HEREDOC.sub(keep_stdin, flat)

    # A backslash-newline joins two lines into one command; any other unquoted
    # newline ends a command, as `;` does. (A backslash-newline inside single
    # quotes is literal to the shell; a message holding one is rare enough to
    # be read as a joined line.)
    flat = flat.replace("\\\n", "")
    lexer = shlex.shlex(flat, posix=True, punctuation_chars=OPERATOR_CHARS)
    lexer.whitespace = " \t\r"
    lexer.whitespace_split = True
    try:
        tokens = list(lexer)
    except ValueError:  # Unbalanced quotes: not a command we can read.
        return None
    if any(is_operator(token) and "(" in token for token in tokens):
        # A subshell's `cd` is not followed here.
        return None

    commits = []
    directory = cwd
    for words in split_commands(tokens):
        if words[0] in DIRECTORY_CHANGERS:
            if words[0] != "cd" or len(words) != 2 or words[1] == "-":
                return None
            directory = directory / Path(words[1]).expanduser()
            continue
        parsed = parse_git_commit(words, directory)
        if parsed is not None:
            commits.append(parsed)
    if len(commits) != 1:
        return None
    options, repo_dir = commits[0]

    messages: list[str] = []
    from_stdin = False
    rest = iter(options)
    for word in rest:
        if word in MESSAGE_FROM_ELSEWHERE or word.startswith(MESSAGE_FROM_ELSEWHERE_PREFIXES):
            return None
        if re.fullmatch(r"-[a-zA-Z]*e[a-zA-Z]*m", word):  # `-em` opens the editor.
            return None
        if word == "--message" or re.fullmatch(r"-[a-zA-Z]*m", word):
            messages.append(next(rest, ""))
        elif word.startswith("--message="):
            messages.append(word.split("=", 1)[1])
        elif word.startswith("-m"):
            messages.append(word[2:])
        elif word in ("-F", "--file"):
            from_stdin = next(rest, "") == "-"
            if not from_stdin:
                return None
        elif word.startswith("--file="):
            from_stdin = word == "--file=-"
            if not from_stdin:
                return None

    if from_stdin:
        fed = [
            stdin_bodies[index]
            for index in range(len(stdin_bodies))
            if STDIN_PLACEHOLDER.format(index) in options
        ]
        if messages or len(fed) != 1:
            return None
        return Commit(message=fed[0], repo_dir=repo_dir)
    if not messages:
        return None

    resolved = []
    for text in messages:
        # A substitution or variable is only known when the shell runs it; a
        # quoted heredoc's body, put back below, is literal.
        if "$" in text or "`" in text:
            return None
        for index, body in enumerate(heredocs):
            text = text.replace(PLACEHOLDER.format(index), body)
        if "__AI_RULES_" in text:
            return None
        resolved.append(text)
    return Commit(message="\n\n".join(resolved), repo_dir=repo_dir)


def is_operator(token: str) -> bool:
    return token != "" and all(char in OPERATOR_CHARS for char in token)


def split_commands(tokens: list[str]) -> list[list[str]]:
    commands, current = [], []
    for token in tokens:
        if is_operator(token):
            if current:
                commands.append(current)
            current = []
        else:
            current.append(token)
    if current:
        commands.append(current)
    return commands


def parse_git_commit(words: list[str], directory: Path) -> tuple[list[str], Path] | None:
    """The options after `commit` and the repository it runs in, when the
    words are a `git commit`."""
    index = 0
    while index < len(words) and (words[index] in WRAPPERS or re.fullmatch(r"\w+=.*", words[index])):
        index += 1
    if index >= len(words) or words[index] != "git":
        return None
    index += 1
    repo_dir = directory
    while index < len(words) and words[index].startswith("-"):
        option = words[index]
        if option in GIT_OPTIONS_WITH_VALUE:
            if option == "-C" and index + 1 < len(words):
                repo_dir = repo_dir / Path(words[index + 1]).expanduser()
            index += 2
        else:
            index += 1
    if index >= len(words) or words[index] != "commit":
        return None
    return words[index + 1:], repo_dir


def git_config(repo_dir: Path, *args: str) -> str:
    result = subprocess.run(
        ["git", "-C", str(repo_dir), "config", *args],
        capture_output=True,
        text=True,
        timeout=HOOK_TIMEOUT_SECONDS,
    )
    return result.stdout.strip()


def commit_msg_runs(repo_dir: Path) -> bool:
    """Whether git will run the commit-msg hook in this repo: it is installed
    and not switched off there (README.md, "Commit Hook")."""
    installed = git_config(repo_dir, "--get", f"hook.{HOOK_NAME}.command") != ""
    switched_off = git_config(repo_dir, "--bool", "--get", f"hook.{HOOK_NAME}.enabled") == "false"
    return installed and not switched_off


def rejection(commit: Commit) -> str | None:
    """commit-msg's explanation when it rejects the message, else None."""
    if not os.access(COMMIT_MSG_HOOK, os.X_OK) or not commit.repo_dir.is_dir():
        return None
    if not commit_msg_runs(commit.repo_dir):
        return None
    with tempfile.NamedTemporaryFile("w", suffix=".COMMIT_EDITMSG", delete=False) as file:
        file.write(commit.message + "\n")
        path = file.name
    try:
        result = subprocess.run(
            [str(COMMIT_MSG_HOOK), path],
            cwd=commit.repo_dir,
            # AI_RULES_PRECHECK: the index here may not be the one the
            # command commits, so commit-msg leaves its staged-file checks to
            # the real commit.
            env={
                **os.environ,
                "CLAUDECODE": os.environ.get("CLAUDECODE") or "1",
                "AI_RULES_PRECHECK": "1",
            },
            capture_output=True,
            text=True,
            timeout=HOOK_TIMEOUT_SECONDS,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None
    finally:
        os.unlink(path)
    if result.returncode != REJECTED:
        return None
    return result.stderr.strip() or "commit-msg rejected the message."


def main() -> int:
    try:
        event = json.load(sys.stdin)
        command = event.get("tool_input", {}).get("command")
        cwd = Path(event.get("cwd") or os.getcwd())
    except (ValueError, AttributeError):
        return 0
    if event.get("tool_name") != "Bash" or not isinstance(command, str):
        return 0

    # Fail open on anything unexpected: commit-msg still runs at commit time,
    # so a pre-check that cannot decide must never block a commit.
    try:
        commit = read_commit(command, cwd)
        reason = rejection(commit) if commit else None
    except Exception as error:  # noqa: BLE001 - see the comment above.
        print(f"claude-commit-precheck: skipped ({type(error).__name__})", file=sys.stderr)
        return 0
    if reason is None:
        return 0

    json.dump(
        {
            "hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "permissionDecision": "deny",
                "permissionDecisionReason": (
                    "Pre-check by ~/.ai-rules/hooks/claude-commit-precheck.py: "
                    "this message would be rejected by the commit-msg hook. "
                    "Fix the message and run the commit again.\n\n" + reason
                ),
            }
        },
        sys.stdout,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
