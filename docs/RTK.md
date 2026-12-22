# RTK - Rust Token Killer

**Usage**: Token-optimized CLI proxy for noisy shell commands (cuts up to 90%
of output). Use it deliberately: it must never change command behavior or hide
details the task needs. This overrides any blanket "always prefix commands
with `rtk`" guidance elsewhere. Do not assume it is installed on every machine.

## When to Use

- High-volume build, test, lint, and typecheck commands where summarized
  output is useful (`npm run build`, `pnpm test`, `cargo test`, `pytest -q`).
- Package/toolchain commands with repetitive logs.
- Non-interactive diagnostics where exact stdout/stderr formatting does not
  matter.

## When to Avoid

- Commands that need exact raw stdout/stderr, precise exit behavior, prompts,
  binary output, or unfiltered logs — including file inspection for editing,
  quoting, or line-specific review, and a diff under review: `rtk git diff`
  and `rtk git show` drop changed lines past 100 per hunk and everything past
  about 500 lines in total.
- Interactive commands, editors, pagers, shell sessions, watchers, REPLs, and
  long-running streaming logs.
- OS-specific commands where a wrapper may alter behavior, environment, TTY
  handling, or shell semantics: PowerShell cmdlets, filesystem operations,
  commands with Unicode paths, and quoting-heavy scripts.
- Clipboard, GUI, Keychain, Credential Manager, simulator, Xcode, Visual
  Studio, signing, launch services, Windows services, registry, or system
  configuration commands.

When in doubt, prefer the raw command.

## Tool Integration

- Claude Code: where `~/.claude/settings.json` registers `rtk hook claude` as a
  PreToolUse hook, it rewrites supported commands automatically, some of those
  under When to Avoid too (`cat`, `git diff`, `xcodebuild`), so a plain command
  is not raw there. Run `rtk proxy <cmd>` whenever you need the unfiltered
  output. The RTK section of `~/.ai-rules/README.md` lists commands to exclude
  for good. Where it is not registered, prefix commands with `rtk` yourself.
- Codex: prefix commands with `rtk` yourself, unless `~/.codex/hooks.json`
  registers `rtk hook codex` (rtk 0.50 or later), which rewrites them as above.
