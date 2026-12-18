# CLAUDE.md

Claude Code entry point. The shared rules live in AGENTS.md and RTK.md,
imported below. Add Claude Code-only rules after the imports.

@~/.ai-rules/AGENTS.md
@~/.ai-rules/docs/RTK.md

## Pull Requests (desktop app)

After opening a PR in the Claude desktop app, bind it to the session and turn
on Auto-fix for it with `mcp__ccd_pr__set_monitor` (`auto_fix: true`) without
asking first. If the app refuses (the PR was not opened by the user's GitHub
account, or the account cannot push to the base repo), say so in one line.
