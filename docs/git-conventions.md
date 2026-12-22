# Git Conventions

## Commit Prefix

- `feat:` New feature (MINOR)
- `fix:` Bug fix (PATCH)
- `docs:` Documentation only
- `style:` Formatting only
- `refactor:` Code restructuring without behavior changes
- `test:` Test changes
- `chore:` Maintenance
- `build:` Build system changes
- `ci:` CI/CD changes
- `perf:` Performance improvements
- `revert:` Revert previous commit

## Commit Body

- Use `-` bullet points.
- Maximum 3 bullet points.

## Verification Trailer

Every commit ends with a `Verified:` trailer that says how the change was
checked. It sits in the final trailer block, with any other trailer, and is
not one of the body's 3 bullets. `~/.ai-rules/hooks/commit-msg` rejects an
agent session's commit without a well-formed one and prints the format.

- `tests` — the automated tests covering the change ran and passed
- `build` — it compiled, type-checked or linted clean
- `run` — the app or command was run and the change was seen working
- `review` — the diff went through the code review in AGENTS.md
- `none (<reason>)` — nothing was run, e.g. `none (docs only)`
- `no run (<reason>)` — a change to what people see that could not be run
  here even after trying, e.g. `no run (needs a physical device)`; no comma
  in the reason

List every one that applies, comma-separated: `Verified: tests, run, review`.

A commit that changes an interface file (components, styles, layouts, or
Swift, Kotlin or Dart that imports a UI framework; README.md lists the exact
rule and the hook names the files) needs `run`, or `no run (<reason>)`, or
`none (<reason>)` when nothing at all was run: tests and a build do not show
the screen. Start the app and whatever
it needs (an API, a database, a simulator) and look at the change. A missing
service you have not tried to start is not a reason for `no run`.

The stamp shares the last block with `Co-Authored-By` and any other trailer,
with no blank line between them; the hook rejects it anywhere else.

The hook checks that a stamp is there, not that it is true, and some commits
never reach it. Those are yours to get right:

- On a machine where the hook does not run (Git older than 2.54, an install
  script not re-run since it was added, or Git's home directory without
  `~/.ai-rules`), nothing rejects a missing stamp. The commit still needs one.
- Write only what happened for this change. A false stamp defeats the query
  below as surely as a missing one.
- A cherry-pick is not checked: it copies a commit as it stands.
  `git revert --no-edit` never reaches the hook, so stamp a revert yourself:
  `git revert --no-commit`, then commit with the trailer.
- A squash merge is written by the host, not by the hook. The squashed
  commit's message must end with one stamp for the whole change: check what
  the host will write, and pass the stamp in the merge body when it would be
  dropped or left in the middle of the message.

```bash
git log --grep='^Verified: none'             # commits nothing checked
git log --invert-grep --grep='^Verified: '   # commits with no stamp
```
