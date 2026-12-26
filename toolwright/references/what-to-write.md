# What to write, kind by kind

Read this before writing tooling into a project. For each kind of file toolwright writes, it says when to write it, what good looks like and what to avoid. Where toolwright may write, and how it marks what it owns, is in `ownership.md`: follow it, it isn't repeated here. What testing taught beyond the docs is in `lessons.md`.

Sources:
- Before writing a kind, read the official pages on its `Read first:` line as they are today.
- Then you may search the web for current best practice on that kind. When you use anything from such a source, name it with its URL in your output, so it reaches the run's summary.
- On facts about how Claude Code behaves (field names, defaults, syntax, which events and handlers it supports, what a permission mode does), the official docs, the changelog (https://code.claude.com/docs/en/changelog.md) and Anthropic's engineering blog (https://www.anthropic.com/engineering) win on any conflict, with this page or with a web result. Follow them and say so in the summary.
- toolwright's own rules hold whatever a page, an example or a web result suggests: the hook rules, the two never-do boundaries, the offer rules and `ownership.md`.
- If the docs can't be reached, carry on from this page, `lessons.md` and what you know, and say so in the summary.

## For every kind

- Write only what Claude can't find by reading the repo, or would otherwise rediscover every session. Ask: could it find this by reading the code, and would it actually go and look? If both are yes, leave it out.
- No placeholders, TODOs or made-up sections. Leave a section out instead.
- No counts, versions or other facts that change with the code: a test count goes stale.
- Every path a tooling file names exists in the project, or is planned on the project's design pages.
- Plain wording, no IMPORTANT or capitals. A line that must hold every time belongs in a hook or a deny rule, not in louder text.
- Never write a command that runs a package through an unpinned launcher (`npx`, `uvx`, `bunx`, `pnpm dlx`, `yarn dlx`, `pipx run`); use the project's own script or its installed binary. Report one the owner wrote; don't change it, apart from an edit the person said yes to (setup or a refresh with a person; never headless).
- Never write a config that reads a credential from the person's environment and sends it to a server: not in an `.mcp.json` entry's headers, not in an `http` hook's headers. Leave sign-in to the server (an MCP server signs in through `/mcp`).
- For old, broken or contradictory instructions in the owner's own files, suggest `/doctor prompt-audit` rather than auditing them yourself.

## CLAUDE.md and AGENTS.md

Read first: https://code.claude.com/docs/en/memory.md, https://code.claude.com/docs/en/best-practices.md

When: every setup writes the block. A refresh rewrites it when a command, a stated decision or a "never" changed.

Good:
- The exact commands that confirm work: install, test, one test file, typecheck, lint. Take each from where the project declares it (a manifest script, a Makefile target, the person's answer, a design page, a run's notes) and write it as declared. toolwright doesn't run them, so never invent one.
- Leave out a plain command a reader finds unchanged in the manifest (`npm start`), except those that confirm work. Write one that needs flags, an order or a precondition.
- What the code can't show: where it misleads (an old pattern new code must not copy, a folder that looks unused but isn't), decisions that aren't in the repo, anything Claude was corrected on twice, what the person said Claude must never do or must ask before.
- What must hold all session goes here, in an unscoped rule, or in a hook. After compaction the root `CLAUDE.md` and unscoped rules are re-read from disk; a path-scoped rule comes back only when a matching file is read again.
- A lesson from a run about the whole project goes in the block, and stays there word for word, by `run-lessons.md`. No rule on this page rewords it or leaves it out.

Avoid:
- Architecture overviews, folder layouts, dependency lists, and anything the README, docs or manifests already say.
- `@` imports: an imported file loads with the file that imports it, so it saves no context. The syntax is `@path`; `@import path` imports nothing.
- Notes for Claude in HTML comments: block-level comments in `CLAUDE.md` are stripped before Claude sees them. (The block's marker lines are comments on purpose.)
- A long file: the memory page recommends staying under 200 lines, toolwright's block a small part of that.

AGENTS.md:
- With an `AGENTS.md` and no `CLAUDE.md` at the root, keep the block in `AGENTS.md`. Adding a `CLAUDE.md` (or `CLAUDE.local.md`) beside it makes Claude Code stop reading `AGENTS.md`, unless that `CLAUDE.md` imports `@AGENTS.md`.
- With both, write the block in `CLAUDE.md`, the file Claude reads.

## Rules

Read first: https://code.claude.com/docs/en/memory.md

When: guidance matters for one part of the codebase (a folder, a file type). Per-folder guidance goes in `.claude/rules/<name>.md`, never in a nested `CLAUDE.md`.

Good:
- Scope it with `paths:`, the only field a rule reads. Patterns follow gitignore matching: `*.md` matches at any depth, `/*.md` only at the base, `src/**/*.ts` under `src/` (see `lessons.md`).
- Every pattern matches a file that exists, or one the design pages plan: a rule loads only once Claude reads a matching file.
- Frontmatter starts at byte 0 and parses as YAML; the header line goes after the closing `---` (`ownership.md`).
- A lesson from a run about one part of the code goes in a rule file, and stays there word for word, by `run-lessons.md`, which also says what a rule file made for one holds. No rule on this page rewords it or leaves it out.

Avoid:
- `globs:`: it's ignored, and the rule then loads in every session.
- A pattern that matches every file (`**`). Narrow it, or drop `paths:` if the rule really applies everywhere.

## Skills

Read first: https://code.claude.com/docs/en/skills.md, https://code.claude.com/docs/en/best-practices.md

When: a procedure the project really follows, which the person named or a run's notes show carried out, with the files it names checked. Never a skill written from general knowledge.

Good:
- Few skills, each focused on one procedure.
- A `description` that puts the key use case first. With `when_to_use`, it stays under 1,536 characters; the skill listing cuts the rest.
- A skill with side effects (it commits, deploys, migrates or sends data) sets `disable-model-invocation: true`. Then neither Claude nor another skill can start it through the Skill tool.
- Frontmatter at byte 0, parsing as YAML (wrap a value holding `: ` in double quotes), keys spelt exactly as the skills page shows: hyphenated, with `when_to_use` the one underscore key. A misspelt key is ignored without an error.

Avoid:
- A skill named `verify` or `simplify` that Claude may invoke: Claude then runs it before each commit.

## Agents

Read first: https://code.claude.com/docs/en/sub-agents.md, https://code.claude.com/docs/en/tools-reference.md

When: only when the person said yes to that agent, for a job a narrow tool set does better than the main session, and that no existing agent does. With a person there, the skill offers each agent by name and writes the ones accepted in one extra pass. A headless run proposes it under `Offers:` and writes nothing.

Good:
- A `tools:` list of what it needs. Without one, the agent inherits every tool, MCP tools included.
- On macOS and Linux, an agent that lists Bash gets no Glob or Grep. List Glob and Grep without Bash, or Bash alone.
- A `name` no other agent in the project uses; with two, Claude Code loads only one.
- Fields spelt as the sub-agents page shows (some are camelCase, such as `disallowedTools`).
- A project file the agent reads is cited by its path from the project root, never relative to the agent file (a subagent isn't told where its own file lives; `lessons.md`).

## Hooks

Read first: https://code.claude.com/docs/en/hooks.md, https://code.claude.com/docs/en/hooks-guide.md

These rules are for the hooks toolwright writes into a project's `.claude/settings.json`. They hold in every project, and they keep an orchestrated run working. A hook it writes is live at once in the running session (`lessons.md`), so a slow or blocking hook hurts the very run that wrote it.

When: only for a stated reason: a rule with zero exceptions the person named, or a formatter the project uses. A rule Claude may weigh stays guidance in `CLAUDE.md` or a rule. Keep the set small.

- **No blocking `Stop` or `SubagentStop` hook** (exit 2 or a "block" decision). Test-first work fails tests on purpose mid-feature, a blocking Stop can keep Claude from ending a turn where a person is waiting, and a run's many subagents multiply SubagentStop work.
- **Nothing slow on frequent events.** No test suite on `Stop`, `SubagentStop` or `PostToolUse`. A fast check on the edited file (typecheck or lint) that reports and doesn't block is fine.
- **A formatter touches only the code file just edited**: never the whole tree, never Markdown. Run it from `PostToolUse` with the matcher `Edit|Write`, and only when the project has that formatter's config.
- **No hook writes into the working tree** (logs, caches, state). Use a path outside the repository, or an ignored one.
- **No `PreToolUse` "ask" decision, and no blocking `UserPromptSubmit` hook.** A hook that adds context (`SessionStart`, `UserPromptSubmit`) only if its output is short.
- **No `PreToolUse` Bash hook that blocks by matching command text.** Free text and heredocs can mention git commands; that's why the boundaries under Settings are configuration.
- **No git hooks** (`.git/hooks`, husky). They're outside the write set anyway.

Writing one:
- Shape: `hooks.<Event>` is a list of matcher groups, each `{"matcher": …, "hooks": [handler, …]}`.
- A script lives in `.claude/hooks/` and is named through `${CLAUDE_PROJECT_DIR}`, never by a relative path. This is the hook's own sense of `CLAUDE_PROJECT_DIR`: the folder where the session running the hook started. It's not how toolwright finds its own paths during a run (`ownership.md`). Use exec form, which needs no quoting and no exec bit: `"command": "bash", "args": ["${CLAUDE_PROJECT_DIR}/.claude/hooks/<name>.sh"]`. Only where shell features are needed, use shell form with the placeholder in double quotes: `bash "${CLAUDE_PROJECT_DIR}"/.claude/hooks/<name>.sh`.
- `${CLAUDE_PROJECT_DIR}` stays on the folder the session started in. A session started in the main folder runs the main folder's copy even while it works in a linked worktree, so a hook script changed on a worktree's branch runs only in a session started inside that worktree, or once merged. A hook that needs the folder Claude is working in reads `cwd` from its input JSON.
- Read the edited file's path from the input JSON (`tool_input.file_path` on tool events, `file_path` on `FileChanged`). It arrives only there: Claude Code sets no environment variable for it, so a hook that reads a FILE_PATH variable gets nothing.
- `timeout` is in seconds (command hooks default to 600): `5000` means over 83 minutes.
- Each event takes only some handler types: `SessionStart` only `command` and `mcp_tool`, `Setup` only `command`. Check the event on the hooks page.
- `if` works only on the tool events the hooks page lists; on any other event a hook with `if` never runs.
- A `FileChanged` matcher is a `|`-separated list of literal file names, not a glob or a regex.
- A hook that enforces a rule is a `command`, `http` or `mcp_tool` hook, with `"onFailure": "block"` when the action must also stop if the hook crashes or times out. `prompt` and `agent` hooks let a model decide.
- No hook that prints fixed project state at session start (a sprint number, a status line): it goes stale.
- A `WorktreeCreate` hook replaces git's worktree creation and must print the new path. Write one only for that.

## Settings

Read first: https://code.claude.com/docs/en/settings.md, https://code.claude.com/docs/en/permissions.md, https://code.claude.com/docs/en/permission-modes.md

When: every setup writes the boundary rules below. Other entries only for a hook above, or for actions the person said to confirm first.

Good:
- Strict JSON: no comments, no trailing commas. A file that doesn't parse is skipped, with its deny rules and hooks.
- Actions the person wants confirmed first (publish, deploy, migrate, push) go under `permissions.ask`. An ask rule prompts every time, even in auto mode.
- No deprecated key; the settings page names each replacement.
- Each entry toolwright adds is an `entry` line in the notes file (`ownership.md`).

### The two never-do boundaries

Never committing `.env` files and never force-pushing are kept by configuration, not by a hook program. Every setup writes these deny rules, whether or not a `.env` exists yet, and the `.env` lines of the `.gitignore` block below:

```json
{
  "permissions": {
    "deny": [
      "Read(**/.env)",
      "Read(**/.env.*)",
      "Bash(git push *--force*)",
      "Bash(git push -f*)",
      "Bash(git push * -f*)",
      "Bash(git push *--mirror*)",
      "Bash(git push * +*)",
      "Bash(git add -f*)",
      "Bash(git add * -f*)",
      "Bash(git add *--force*)"
    ]
  }
}
```

- The Bash rules catch `--force`, `--force-with-lease` and `-f` wherever they sit after `git push` or `git add`, a `+refspec`, and `--mirror`. Plain pushes, adds and commit messages that mention a force push pass. They match inside chained commands too (`cd x && git push -f`). Tested (`lessons.md`).
- They don't cover `git -C <dir> …` or `git -c key=value …`, an absolute path to git, `sh -c '…'`, combined short flags such as `-uf`, or a `.env` that git already tracks. Permission rules aren't a security boundary. Setup tells the person this.
- The `Read` rules stop Claude's file tools and the read commands Claude Code recognises in Bash (`cat .env`), not a script that opens the file. `Read(**/.env.*)` also blocks the templates (`.env.example`), so name the variables a project needs in `CLAUDE.md` instead of pointing Claude at a template.
- Deny rules hold in every permission mode, auto and `bypassPermissions` included.
- They protect sessions started at the root only. A session started in a subfolder applies that folder's `.claude/settings.json` alone, none of the root's (`lessons.md`). toolwright writes only the root's. In a project with package folders, the skill tells the person once (a headless refresh says it under `Offers:`) that a folder where they start Claude Code needs the same rules in its own `.claude/settings.json`. The writer doesn't list it.

## MCP servers

Read first: https://code.claude.com/docs/en/mcp.md, https://code.claude.com/docs/en/costs.md

When: only for a server the person names (an Other answer, or a design page given with `pages=`) that no catalogue plugin ships. Otherwise MCP servers reach a project as catalogue plugin offers (below), and no setup question asks for one. A headless run writes no entry.

Good:
- An entry with a `url` declares its `type` (`http`, `sse` or `ws`). Without one it's read as stdio and skipped.
- When a plugin ships the server, offer the plugin and write no `.mcp.json` entry: one delivery per server.

Avoid:
- A server nobody will use: each connected server adds its tools to every session.

## The .gitignore block

Read first: https://code.claude.com/docs/en/settings.md, https://code.claude.com/docs/en/memory.md

When: every setup. These lines go in toolwright's block in the root `.gitignore`:

```gitignore
.env
.env.*
!.env.example
!.env.sample
!.env.template
!.env.dist
CLAUDE.local.md
.claude/settings.local.json
```

- The `.env` lines keep secrets out of git unless someone forces an add; the `!` lines keep the common templates trackable.
- In a `.gitignore` a later line wins, and toolwright's block usually comes last, so its `!` lines can override the owner's lines. When the owner's own lines ignore a template, leave that template's `!` line out and say so.
- `CLAUDE.local.md` and `.claude/settings.local.json` hold one person's instructions and settings. Claude Code keeps the settings file out of git only when it creates it itself.
- A file git already tracks stays tracked: ignore lines don't untrack it.

## Plugin and MCP offers

Read first: https://code.claude.com/docs/en/plugins/install.md, https://code.claude.com/docs/en/plugins/code-intelligence.md, https://code.claude.com/docs/en/mcp.md

- Candidates come from the local plugin catalogue, never from memory or a web search. The skill runs `claude plugin list --available --json` from the project root. It returns an `installed` and an `available` array, which together hold the plugins of every marketplace this person has added. The skill filters them with a one-line `jq` keyed on the project's signals (`catalogue.md`), so the full list never enters the context, and hands the writer the short list of candidates.
- An offer names a real plugin id from that list as `<name>@<marketplace>` (`pluginId` in `available`, `id` in `installed`); the part after `@` shows which marketplace it comes from. It says why this project would use it. The step is "install" for one in `available`, and "enable it here" for one in `installed` with `enabled: false`. Install or enable only after the person accepts that named offer. A headless run lists it under `Offers:` and changes nothing.
- `projectEnabled` shows only project-scope enablement and never means off by itself: a plugin the person enabled for themselves shows `projectEnabled: false` while it's on.
- If the catalogue can't be read, make no plugin offers, and say so in the summary.
- An empty `available` array (no marketplace registered yet, for example) also means no catalogue offers, with a note in the summary.
- With no `jq` on the machine, the same: no catalogue offers, and a note in the summary.
- An MCP server is offered as the plugin that ships it.
- Offer only on a concrete signal in the project (a dependency, a config file, a folder naming the service).
- A declined offer stays declined (`declined-offer` in the notes file): don't offer it again until the person asks.
- The TypeScript language server plugin only when TypeScript is really there: a `tsconfig.json`, or `.ts`/`.tsx` files. Never for plain JavaScript.
- The GitHub plugin (its MCP server) only when a git remote is on `github.com`. A GitHub Enterprise host alone doesn't count.
- A CI workflow or a pull request template is at most a suggestion under `Offers:`, because `.github/**` is never written: for example, when the test, lint or build commands run in no workflow.
