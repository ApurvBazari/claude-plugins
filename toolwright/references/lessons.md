# Lessons from testing

What testing showed about Claude Code that the docs don't say, said differently, or said only later. Each lesson ends with how it was learned and the Claude Code version. A lesson from an older version hasn't been re-tested since: if today's docs say otherwise, follow the docs and say so in the summary. The guidance these lessons lead to is in `what-to-write.md`.

## Permissions and protected paths

- A Bash deny rule matches inside a chained command: Claude Code splits `&&`, `||`, `;` and `|` and checks each part, so `cd sub && git push --force origin main` was denied by `Bash(git push --force:*)`. But a rule matches each part from its start, as written: the same rule missed `git push origin main --force` and `git -C sub push --force origin main`. The mid-pattern rules in `what-to-write.md` denied all nine force-push and forced-add spellings tried, and let a plain push, a plain add and a commit message mentioning a force push through. How: probed, Claude Code 2.1.340.
- Writes under `.claude/` are denied in `default` and `acceptEdits` when nobody is there, from the main loop and from a subagent alike, even with Write in the allowed tools. `auto` sends them to the classifier (which allowed them), `bypassPermissions` allows them, `dontAsk` denies them, and allow rules such as `Edit(.claude/**)` don't help. The root `.mcp.json` is a protected file too (the permission-modes page lists it), so an unattended `acceptEdits` run can write only the root `CLAUDE.md`, `AGENTS.md` and `.gitignore`. How: probed, Claude Code 2.1.340 (with no permission mode and in `auto` also on 2.1.318); the permission-modes page's protected-path table agrees.
- Accept edits mode asks before every `mv`, so a headless run in that mode needs an allow rule such as `Bash(mv *)` to move a file. How: read in the changelog, Claude Code 2.1.340.
- A session started in a subfolder applies that folder's `.claude/settings.json` alone, none of the root's: a `Read(**/.env)` deny at the root didn't stop a read in a session started in `apps/web`, while the same rule in `apps/web/.claude/settings.json` did. How: probed headless and confirmed in an interactive session, Claude Code 2.1.337; the settings page now says the shared file is read from the session's primary working directory.

## Hooks

- Hooks and settings written mid-session take effect in that same session: a `PreToolUse` hook Claude wrote into `.claude/settings.json` ran before each of the session's later Bash calls. How: probed, Claude Code 2.1.340.
- In a session started in the main folder, a hook named through `${CLAUDE_PROJECT_DIR}` runs the main folder's copy of its script: `CLAUDE_PROJECT_DIR` named the main folder at every run, while a linked worktree held a changed copy. Claude's `cd` into the worktree didn't carry to its next Bash call, so the probe never saw Claude working inside the worktree; the hooks page's worktree note says `${CLAUDE_PROJECT_DIR}` stays put there too. How: probed, Claude Code 2.1.340; the hooks page agrees.
- A hook's `timeout` is in seconds: with `timeout: 3`, a hook that slept 1 s and then 6 s was stopped after its first step. Defaults: 600 for command, http and mcp_tool hooks, 30 for prompt, 60 for agent. How: probed, Claude Code 2.1.318; the hooks page agrees.
- With `args` (exec form) Claude Code spawns `command` with no shell and substitutes `${CLAUDE_PROJECT_DIR}` into `command` and each `args` element as a plain string: `bash` with `${CLAUDE_PROJECT_DIR}/<script>` as the first element ran the script inside the project, and an element holding a space arrived as one argument. How: probed, Claude Code 2.1.319.
- In exec form, a `command` of `${CLAUDE_PROJECT_DIR}/<path>` with empty `args` runs that script directly, a project root holding a space included, with `CLAUDE_PROJECT_DIR` in its environment and the event's JSON on stdin. The script needs a shebang and its exec bit. How: probed, Claude Code 2.1.325.
- A `prompt` hook on `SessionStart` never runs: its model wasn't called, Claude Code reported the hook as failed at startup, and the file's other hooks still ran. How: probed, Claude Code 2.1.319.
- A `WorktreeCreate` hook replaces git's worktree creation: Claude Code uses the path it prints, and a hook that printed status lines instead made worktree creation fail. How: probed, Claude Code 2.1.318.

## CLAUDE.md and rules

- A `CLAUDE.md` line `@path/to/file` imports that file; a line `@import path` imports nothing. How: probed, Claude Code 2.1.318.
- Rule `paths:` follow gitignore matching (Claude Code uses the `ignore` library): a pattern with no slash, such as `*.md`, matches at any depth, and a leading `/` anchors it to the rule's base folder. A trailing `/**` is dropped first, so in the probe `x/**` also matched a nested `…/x/` folder; write `x/**/*` (as the docs do) or `/x/**`. How: probed with an `InstructionsLoaded` hook and read in the binary, Claude Code 2.1.294; the memory page's pattern table now agrees for `*.md`.
- A rule scoped with `globs:` instead of `paths:` has no scope and loads in every session. How: probed, Claude Code 2.1.318.
- Frontmatter counts only at byte 0: a rule with an HTML comment line above its frontmatter lost its `paths:` scope and loaded in every session. So a header line goes after the closing `---`. How: probed, Claude Code 2.1.318.

## Skills and agents

- Skill frontmatter keys must be spelt exactly, hyphenated: with `disable_model_invocation: true` the skill was still started through the Skill tool, while `disable-model-invocation: true` refused the call. An unknown key is ignored without an error. How: probed, Claude Code 2.1.319.
- A skill with `disable-model-invocation: true` can't be started through the Skill tool, by Claude or by another skill: the call errors and tells Claude to ask the person to run it. How: probed, Claude Code 2.1.318, and seen again on 2.1.319.
- On macOS and Linux an agent whose `tools` list Bash gets no Glob or Grep (Bash's `find` and `grep` stand in); one that lists them without Bash keeps them. How: probed (Glob, on macOS), Claude Code 2.1.318; the tools reference now says the same.
- A subagent isn't told where its own definition file lives, so a path written relative to the agent file doesn't resolve and the agent searches the disk for it, which in toolwright's smoke run took up to 35 searches (one agent never found its file) and may load another version's copy; in a plugin agent, `${CLAUDE_PLUGIN_ROOT}` is filled in with the plugin's folder. How: probed, and seen in toolwright's own smoke run, Claude Code 2.1.341.
- A frontmatter value holding `: ` must be wrapped in double quotes to parse as YAML. Claude Code and `claude plugin validate --strict` accepted the unquoted form, but a strict YAML parser rejects it, and the memory page says a rule whose frontmatter doesn't parse loads as if it had no `paths`. How: observed, Claude Code 2.1.314.
