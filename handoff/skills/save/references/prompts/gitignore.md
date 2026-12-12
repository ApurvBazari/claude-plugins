# Gitignore Question — Save Step 7

Verbatim question for Step 7 of the save skill (`../../SKILL.md`). This is the authoritative source. Do not paraphrase the option text.

## When to ask

Only when the facts block printed `ask_gitignore=yes` and no `link=` line names `.gitignore`. When `.gitignore` is a link, Step 7 says what to tell the user instead, and the file is not changed.

The block prints `ask_gitignore=no` when the project is not in a git repository, when `.claude/handoff/` already exists, or when the `.gitignore` in the current folder is not a link and has a plain `.claude` or `.claude/handoff` line. Ask before the state folder is created.

## AskUserQuestion (single-select, 2 options)

- **Add `.claude/handoff/` to .gitignore** *(Recommended)* — "I'll add it now so the handoff is never committed by accident."
- **Skip** — "Don't touch .gitignore."

## Per-option behavior

| Selection | Action |
|---|---|
| Add | Append `.claude/handoff/` to `.gitignore` on its own line (after a blank line if the file doesn't end in one). If `.gitignore` does not exist, create it with that one line. |
| Skip | Do not modify `.gitignore`. |

Neither option writes a settings file. After a save, `.claude/handoff/` exists, so the question is not asked again.
