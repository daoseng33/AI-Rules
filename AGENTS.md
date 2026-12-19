# AGENTS.md

## Mandatory Requirements

- Use Traditional Chinese for all responses by default. Switch languages only when the user explicitly requests it.
- Before making changes, running tools, writing code, or planning implementation, first read the project's AI rules and follow them as the highest-priority project-level guidance.
- Use `rtk` for noisy build, test, and lint output when a summary is enough; never for commands that need exact output, interactive tools, or Keychain/Xcode/simulator/system commands (details in RTK.md).
- Ask before any call that costs money or plan credits beyond the coding tool's own session (a paid API, paid image generation, any metered service): say what it is for and roughly what it costs, then wait for a yes. A request that names the paid call is the yes. Having the key is not permission (details in `~/.ai-rules/docs/api-keys.md` and `~/.ai-rules/docs/image-generation.md`).

## Rules Organization

**The entry file is a map, not an encyclopedia.**

Follow the layered docs structure from OpenAI's harness engineering practice
(https://openai.com/index/harness-engineering/):

- This file holds only baseline rules plus a table of contents pointing to
  deeper docs. Keep it short.
- Topic-specific rules (technical architecture, design, plans, references)
  live as separate files under `docs/`, indexed and cross-linked from the
  Docs Index below.
- Prefer progressive disclosure: give the agent a small, stable entry point
  that says where to look next, instead of front-loading everything.
- When a rule grows beyond a few lines or covers a single domain, move it
  into `docs/` and leave a link in the Docs Index.
- Rules only grow unless pruned. When you add a rule, delete the one it
  replaces or repeats; once a check enforces a rule, cut its prose down to a
  pointer to the check.
- Write rules tool-neutrally; where a step differs per tool, list each tool's
  variant in place. Codex cannot import files, so anything it must always see
  stays in this file. CLAUDE.md only imports this file plus Claude-only rules.
- Sync only when the user asks: `git -C ~/.ai-rules pull`; on Windows, then
  run `~/.ai-rules/scripts/install-windows.ps1`.

## Corrections Become Checks

**A check is enforced. Prose is only read.**

When the user corrects you or asks for a new rule, use the strongest form
that fits, in this order:

1. Make the mistake impossible: a type, an API or a structure that cannot
   express it (e.g. Explicit State in coding-principles.md).
2. A deterministic check: a lint rule, test, compiler setting, CI step or
   tool hook, whose error message names the root-cause fix.
3. Prose in these rules, only when the correction needs judgment or no check
   can express it. A bug that review should have caught goes in the
   project's Review Checklist (Code Review below).

A check on code lives in the project that owns the code, not in this repo.
Add it in the same task when it is small; otherwise propose it as the next
task. If existing code fails the new check, exempt it explicitly and report
it (Changing Existing Code) rather than widening the task.

## Docs Index

Always use the `~/.ai-rules/docs/` paths below (the install scripts link
`~/.ai-rules` to the AI-Rules repo) — relative `docs/` paths would resolve to
the current project's own `docs/`. Read the relevant doc before working in
its domain:

- [~/.ai-rules/docs/RTK.md](~/.ai-rules/docs/RTK.md) — when to use or avoid
  rtk (Claude Code auto-imports it); read before running noisy commands
- [~/.ai-rules/docs/git-conventions.md](~/.ai-rules/docs/git-conventions.md) —
  commit prefix, body format and the `Verified:` trailer that a commit hook
  enforces; read before any commit
- [~/.ai-rules/docs/release-conventions.md](~/.ai-rules/docs/release-conventions.md) —
  version tagging, re-release version bump + build reset, AI-decided SemVer
  bump; read before any release
- [~/.ai-rules/docs/coding-principles.md](~/.ai-rules/docs/coding-principles.md) —
  Think Before Coding, Simplicity First, Changing Existing Code, Safe Value Access,
  Explicit State, Goal-Driven Execution, Honest Checks (never weaken a check
  to pass, flaky tests), Language Choice (prefer strongly typed, strict
  languages such as Rust); read before planning, writing, or editing code or
  tests
- [~/.ai-rules/docs/error-handling.md](~/.ai-rules/docs/error-handling.md) —
  classify, propagate or handle, what the user sees, recovery, cancellation,
  log privacy, non-fatals, no silent swallowing, failure-path tests; read
  before writing or changing any code that can fail
- [~/.ai-rules/docs/analytics.md](~/.ai-rules/docs/analytics.md) — the
  events every user-facing feature ships with, a typed event catalog, when an
  event fires, privacy and consent, signals for server paths, no new SDK
  without the owner; read before building or changing a user-facing feature,
  flow, server endpoint or background job
- [~/.ai-rules/docs/llm-features.md](~/.ai-rules/docs/llm-features.md) —
  prompts and model settings as code, structured output, evals as the tests
  of an LLM feature, cost and latency limits, model changes; read before
  writing or changing a prompt, model, its parameters, retrieval, or code
  that calls an LLM
- [~/.ai-rules/docs/api-keys.md](~/.ai-rules/docs/api-keys.md) — OpenAI and
  Anthropic API keys are in the macOS Keychain or Windows Credential Manager;
  ask before a paid call; read before any task needing one
- [~/.ai-rules/docs/image-generation.md](~/.ai-rules/docs/image-generation.md) —
  make images locally first and ask before using a paid image tool (overrides
  any skill that generates images automatically); read before creating any
  image
- [~/.ai-rules/docs/obsidian-vault.md](~/.ai-rules/docs/obsidian-vault.md) —
  the owner's Obsidian vault: decision-log format and what may be written;
  read when the owner makes, reverses or rejects a project decision (log it
  there), and before reading or writing the vault
- [~/.ai-rules/docs/autonomous-execution.md](~/.ai-rules/docs/autonomous-execution.md) —
  the full stop conditions, the three-round limit on a failing check and the
  non-reasons to stop; read before stopping to ask the user

## Code Review

After any task that changes code (feature, bug fix, refactor), review the
diff for correctness bugs and apply the fixes before the final summary —
Claude Code: start the `fable-reviewer` subagent (`agents/fable-reviewer.md`,
Fable at medium effort; it reports and never edits). Give it the target and
the project, not your own conclusions, and never pass it a model. Verify each
finding, then apply the fixes yourself. Codex: review the full diff yourself.
In the same pass, check the diff yourself for implicit state machines
(Explicit State in `~/.ai-rules/docs/coding-principles.md`), for failure
paths that break `~/.ai-rules/docs/error-handling.md`, and for a user-facing
feature or server path without the events and signals in
`~/.ai-rules/docs/analytics.md`. Skip the review
for docs-only changes or when the user says not to review; when the user
names another effort level, pass it as the subagent's effort instead.

A project keeps what its reviewer must look for under a `Review Checklist`
heading in its entry rules file (`AGENTS.md` or `CLAUDE.md`). Read it before
the review starts and check the diff against it. When a bug got past review,
add the line that would have caught it.

## Response Format

When finishing a task, summarize:

1. What changed
2. Files changed
3. Tests added or updated
4. Verification evidence: what you ran and its result; a screenshot for a
   UI change; a state diagram for a change to a state machine. Then what
   only a human can check, and how
5. Known limitations
6. Suggested next task

## Autonomous Execution

**Decide it yourself. Verify it yourself. Only stop for humans when you
genuinely can't.**

Default: finish the whole task without checking in, and verify the result
yourself (tests, build, run the app, screenshots) before calling it done.
Routine judgment calls are yours to make - state the assumption and keep
going. Stop only for a decision that is the human's to make (product or scope
tradeoffs, irreversible or outward-facing actions, credentials, spending such
as a paid API call), QA that only a human can do, or when any assumption
would be unsafe. A failure, a blocked sub-step, or two reasonable approaches
are not reasons to stop; the same check still failing after three fix rounds
is (details in `~/.ai-rules/docs/autonomous-execution.md`).
