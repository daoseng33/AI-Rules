# AI-Rules

One set of global rules for AI coding agents, shared by **Claude Code** and
**Codex** from a single source of truth.

## How It Works

| Tool | Global file it loads | What that file is |
|---|---|---|
| Claude Code | `~/.claude/CLAUDE.md` | This repo's `CLAUDE.md`, which imports `AGENTS.md` and `docs/RTK.md` |
| Codex | `~/.codex/AGENTS.md` | This repo's `AGENTS.md` (Codex has no import mechanism) |

`~/.ai-rules` points at this clone. Both tools read the topic docs on demand
through the Docs Index in `AGENTS.md`, which uses `~/.ai-rules/docs/...` paths
so the links resolve from any project.

## Repository Layout

```
AI-Rules/
├── .gitattributes       Keeps the hooks and shell scripts on LF line endings
├── .github/workflows/   CI: runs the hook and Windows install tests
├── AGENTS.md            Shared entry point: baseline rules + Docs Index
├── agents/              Claude Code subagents (fable-reviewer: the Code Review step)
├── CLAUDE.md            Claude Code entry point: imports AGENTS.md and docs/RTK.md
├── docs/                Topic rules, read before working in their domain
│   ├── RTK.md
│   ├── analytics.md
│   ├── api-keys.md
│   ├── autonomous-execution.md
│   ├── coding-principles.md
│   ├── error-handling.md
│   ├── git-conventions.md
│   ├── image-generation.md
│   ├── llm-features.md
│   ├── obsidian-vault.md
│   └── release-conventions.md
├── hooks/
│   ├── commit-msg       Git hook: an agent's commit needs a Verified: trailer
│   ├── claude-commit-precheck.py
│   │                    Claude Code hook: runs commit-msg before the commit
│   └── tests/           Their test suites
└── scripts/
    ├── get-secret.ps1
    ├── install-macos.sh
    ├── install-windows.ps1
    └── tests/           Test suite of install-windows.ps1
```

## What the Rules Cover

**`AGENTS.md`** — loaded in every session:

| Section | Summary |
|---|---|
| Mandatory Requirements | Reply in Traditional Chinese; read the project's AI rules first; use `rtk` for noisy output; ask before any call that costs money or plan credits |
| Rules Organization | The entry file is a map; topic rules live in `docs/`; write rules tool-neutrally; prune a rule when another replaces it or a check enforces it |
| Corrections Become Checks | Turn a correction into a type, lint rule, test or hook first; prose only when it needs judgment; a bug review missed goes in the project's Review Checklist |
| Docs Index | Each topic doc and when to read it |
| Code Review | After any code change, review the diff and apply fixes (Claude Code: the `fable-reviewer` subagent, Fable at medium effort), including implicit state machines, error handling and missing analytics; read the project's `Review Checklist` first |
| Response Format | Finish with: what changed, files, tests, verification evidence, limitations, next task |
| Autonomous Execution | Decide and verify yourself; hand off to a human only for decisions, human-only QA, unsafe assumptions, or a check still failing after three fix rounds (details in `docs/autonomous-execution.md`) |

**`docs/`** — read on demand:

| File | Read before | Summary |
|---|---|---|
| `coding-principles.md` | Planning or writing code | Think before coding, simplicity first, improving existing code with stated reasons and verification, safe value access, explicit state instead of implicit state machines, goal-driven execution, test scope and working under a Claude Code `/goal`, honest checks (never weaken a check to pass, how to treat a flaky test), strict typed languages such as Rust |
| `error-handling.md` | Writing code that can fail | Classify errors, handle once, user-facing failures, retry, cancellation, log privacy, non-fatals, no silent swallowing, failure-path tests |
| `analytics.md` | Building or changing a user-facing feature, flow, server endpoint or job | Each feature ships with shown/completed/failed events, a typed event catalog, events fire once after the outcome is confirmed, no personal data, consent honoured, operational signals for server paths, a fake tracker in tests, no new SDK or vendor without the owner |
| `git-conventions.md` | Any commit | Commit prefixes; body as up to 3 `-` bullets; a `Verified:` trailer on every commit saying how it was checked, enforced by the commit hook |
| `release-conventions.md` | Any release | Tag every release, bump the version on re-release, AI picks the SemVer bump |
| `llm-features.md` | Writing or changing a prompt, model, its parameters, retrieval, or code that calls an LLM | Prompts and model settings as reviewed code, schema-validated output, evals as the tests of an LLM feature (fixed pass rule, a yes before a paid run), tests with a fake client, cost and latency caps, model switches as the owner's decision |
| `api-keys.md` | Tasks needing an API key | OpenAI and Anthropic keys come from the macOS Keychain or Windows Credential Manager at runtime, never printed; ask before a paid call |
| `image-generation.md` | Creating an image | Make images locally first; ask before using a paid image tool |
| `obsidian-vault.md` | The owner makes a project decision, or reading or writing the vault | Decision-log format, what may be written to the owner's Obsidian vault, git backup around automated writes |
| `autonomous-execution.md` | Stopping to ask the user | The full stop conditions, the three-round limit on a failing check, and the non-reasons to stop |
| `RTK.md` | Noisy commands | When to use or avoid `rtk`, and how each tool integrates it |

## Install

### macOS

```bash
git clone https://github.com/daoseng33/AI-Rules.git ~/Workspace/AI-Rules
~/Workspace/AI-Rules/scripts/install-macos.sh
```

The script creates symlinks, so edits and `git pull` take effect in the next
session:

- `~/.ai-rules` → the clone
- `~/.claude/CLAUDE.md` → `CLAUDE.md`
- `~/.codex/AGENTS.md` → `AGENTS.md`
- `~/.claude/docs` → `docs/` (legacy path, see History)
- `~/.claude/agents/<name>.md` → each file in `agents/`

It also writes two keys to the global git config, which install the
[commit hook](#commit-hook) for every repo on the machine.

### Windows (PowerShell)

```powershell
git clone https://github.com/daoseng33/AI-Rules.git $HOME\Workspace\AI-Rules
powershell -ExecutionPolicy Bypass -File $HOME\Workspace\AI-Rules\scripts\install-windows.ps1
```

File symlinks need admin rights on Windows, so the script instead:

- links `~/.ai-rules` (and the legacy `~/.claude/docs`) with directory
  junctions,
- writes `~/.claude/CLAUDE.md` as a one-line import of `~/.ai-rules/CLAUDE.md`,
- copies `AGENTS.md` to `~/.codex/AGENTS.md`,
- copies each file in `agents/` to `~/.claude/agents/`.

It writes the same two keys to the global git config as the macOS script, for
the [commit hook](#commit-hook).

Both scripts back up an existing file or directory as `<name>.bak.<timestamp>`
before replacing it (an existing link is replaced and its old target printed),
restore the previous state if a step fails, honor `CLAUDE_CONFIG_DIR` and
`CODEX_HOME`, warn when a `~/.codex/AGENTS.override.md` would shadow the
rules, and are safe to re-run, including from the `~/.ai-rules` path.

## Commit Hook

`hooks/commit-msg` rejects a commit made from an AI agent session unless its
message ends with a well-formed `Verified:` trailer
(`docs/git-conventions.md`). The message it prints gives the line to add.

- **Who it checks.** A session whose commands carry `AI_AGENT`, `CLAUDECODE`
  or `CODEX_THREAD_ID`. Claude Code sets the first two, Codex the third. A
  commit made by hand passes.
- **A change to what people see.** When the commit adds, changes, deletes
  or renames an interface file, the stamp must include `run`, or
  `no run (<why>)`, or be `none (<why>)`. Interface files are `.tsx`,
  `.jsx`, `.vue`, `.svelte`, `.astro`, `.html`, `.htm`, stylesheets, `.xib`,
  `.storyboard` and Android `res/layout*/*.xml`, plus `.swift` that imports
  SwiftUI, UIKit or AppKit, `.kt` that imports Compose UI, Material,
  Foundation or Animation (not Compose Runtime alone), and `.dart` that
  imports Flutter's material, cupertino, widgets, rendering or painting (not
  foundation alone), in either the new or the old version of the file. Test
  files (`*.test.*`, `*.spec.*`, `*Tests.swift`, `*Test.kt`, `*_test.dart`,
  anything under `__tests__/` or `__snapshots__/`) are not. It reads the
  index being committed, so `commit -a` and `commit <paths>` are checked
  too. An amend is checked only for what it adds to the commit, and a mode
  change (`chmod`) counts as a change. An HTML or CSS fixture that nobody
  sees is stamped `no run (<why>)`.
- **Tools that commit for the agent.** A script or release tool run from an
  agent session (fastlane's `commit_version_bump`, `npm version`) is checked
  like any other commit and fails halfway without a stamp. Put the trailer in
  the message that tool writes, e.g. `Verified: none (version bump)`, or use
  the off switch below in that repo.
- **Codex.** `CODEX_THREAD_ID` is set in Codex's source (read 2026-12-22) and
  was in the environment of every command in the spawn log of a Codex desktop
  app (0.140, Windows). Nobody has watched the hook reject a commit inside
  Codex yet; where it does not, ask Codex to run
  `env | grep CODEX_THREAD_ID` (PowerShell: `$env:CODEX_THREAD_ID`). A command
  you type yourself with `!` in Codex carries it too, so a commit made that way
  is checked.
- **How it is installed.** As a config-based hook in the global git config
  (`hook.ai-rules-verified.event` and `.command`), so it applies to every
  repo and each repo's own `.git/hooks` keep running beside it. This needs
  Git 2.54 or later; an older Git ignores the keys, and the install scripts
  warn.
- **Switch it off in one repo:**
  `git config hook.ai-rules-verified.enabled false`.
- **Remove it:** `git config --global --remove-section hook.ai-rules-verified`.
- **What it does not check.** Whether the stamp is true (a commit
  that only changes visible text in a `.ts` messages file is not seen as an
  interface change); merge commits,
  rebases, cherry-picks and autosquash commits, which it lets through;
  `git revert --no-edit` and a host's squash merge, which never run it; and
  a commit an agent makes through a git MCP server or a GUI, whose process
  carries no marker.
- **Windows.** Git runs the hook with its own `sh`, also for a commit made from
  PowerShell. That `sh` looks for `~/.ai-rules` in Git's home directory; when
  `HOME` points somewhere else, the install script warns and the hook lets
  commits through.
  `.gitattributes` keeps the hook on LF line endings in new checkouts. A clone
  made before it may still have CRLF, which Git Bash accepts but WSL does not.
  To convert it, with nothing uncommitted in `hooks`, delete that folder and
  run `git checkout -- hooks`.

Run its tests with `hooks/tests/commit-msg-test.sh` (Windows: from Git Bash).
They install the hook into a throwaway `HOME` and never touch the real git
config. `scripts/tests/install-windows-test.sh` does the same for
`install-windows.ps1`, under Windows PowerShell 5.1 and PowerShell 7. CI runs
both on every pull request and on `main`, the first on macOS, Ubuntu and
Windows, the second on Windows (`.github/workflows/hook-tests.yml`).

### Claude Code commit pre-check

`hooks/claude-commit-precheck.py` is a Claude Code `PreToolUse` hook. When a
Bash call is a `git commit` whose message it can read exactly from the
command (`-m`, `--message`, or a quoted heredoc via `-m "$(cat <<'EOF'` or
`-F -`), it runs `hooks/commit-msg` on that message first and denies the
call with commit-msg's own explanation. A malformed stamp is then caught
before a repo's pre-commit hooks (which may run a whole test suite) start.

It is not a second validator: the rules live only in `commit-msg`, which
still runs at commit time. At plan time the index may not be the one the
command commits (`git add x && git commit`, `commit -a`), so it sets
`AI_RULES_PRECHECK` and commit-msg leaves the interface-file check to the
real commit. Never set `AI_RULES_PRECHECK` yourself: it is not a way
around the check. The pre-check never changes the command, and lets
the call through on anything it cannot read exactly: an editor, `-F <file>`,
`--no-edit`, `--fixup`, `--trailer`, a message with `$` or a backquote, two
commits in one call, a `pushd` or subshell, or an error of its own. It
checks only where git would run commit-msg: not in a repo that switched it
off, nor on a machine without it installed.

Not installed by the install scripts, since `~/.claude/settings.json` is
yours. Register it there under `hooks.PreToolUse`, beside any other Bash
hook:

```json
{
  "matcher": "Bash",
  "hooks": [
    {
      "type": "command",
      "command": "h=\"$HOME/.ai-rules/hooks/claude-commit-precheck.py\"; [ -x \"$h\" ] || exit 0; \"$h\"",
      "timeout": 15
    }
  ]
}
```

Do not register it on Windows. Python cannot start `commit-msg` directly there,
so it would check nothing, and where `python3` is only the Microsoft Store
placeholder, every Bash call would report a hook error. The commit hook itself
still checks the message at commit time.

Run its tests with `hooks/tests/claude-commit-precheck-test.sh` (CI runs them
beside the commit-msg suite, except on Windows).

## RTK

`docs/RTK.md` tells agents when to use rtk. rtk's own hook rewrites commands
whatever the rules say, so list the ones that must always stay raw in rtk's
config file:

- macOS: `~/Library/Application Support/rtk/config.toml`
- Windows: `%APPDATA%\rtk\config.toml`

```toml
[hooks]
exclude_commands = ["xcodebuild", '^git (.* )?(diff|show)\b']
```

An entry that starts with `^` is a regex. A plain `"git diff"` would miss
`git -C <dir> diff` and `git --no-pager diff`.

On macOS, do not run `rtk init -g` or `rtk init -g --codex`: they add a line to
`~/.claude/CLAUDE.md` or `~/.codex/AGENTS.md`, which are symlinks to this repo's
files. For the Claude Code hook alone, use `rtk init -g --hook-only`.

## Update

- macOS: `git -C ~/.ai-rules pull`.
- Windows: `git -C ~/.ai-rules pull`, then re-run
  `~/.ai-rules/scripts/install-windows.ps1` (Codex and the Claude Code
  subagents use copies).
- A machine set up before `~/.ai-rules` existed (only `~/.claude/CLAUDE.md`
  linked to the clone) must run its install script once after pulling.
  Without `~/.ai-rules`, Claude Code's imports load nothing and it runs with no
  global rules.
- A machine set up before its install script installed the commit hook must
  run that script once after pulling; until then no commit is checked.

## Verify

- Claude Code: start a new session, run `/context`, and check that
  `CLAUDE.md` and `AGENTS.md` are listed under Memory files.
- Codex: start a new session and ask what its global rules say about code
  review for Codex.

## Editing the Rules

- Shared rules go in `AGENTS.md` or `docs/`. Keep `AGENTS.md` short and move
  single-domain rules into `docs/`.
- Every new doc gets a Docs Index entry that says when to read it.
- When a step differs per tool, list each tool's variant in place. Put a rule
  only Claude Code needs in `CLAUDE.md`, after the imports. A rule only Codex
  needs stays in `AGENTS.md`, because Codex cannot import files.
- Commit messages follow `docs/git-conventions.md`.

## History

Codex rules used to live in the separate `daoseng33/codex-config` repo, now
archived. Topic docs used to live at `~/.claude/docs`; the install scripts
still link that path because some projects' rules reference it. Use
`~/.ai-rules/docs` in new references.
