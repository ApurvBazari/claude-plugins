# toolwright — Internal Conventions

Sets up a project's Claude Code tooling (setup, with a person) and keeps it current (refresh, a person or the orchestrator), reading today's Claude Code docs. It is made only of Markdown skills, agents and references. Claude does the work in its own session and in subagents; nothing in the folder runs as code.

## What the folder holds

| Path | What it is |
|---|---|
| `.claude-plugin/plugin.json` and the listing icon beside it | the manifest, then the directory listing icon (a 512 px PNG) and its SVG source; nothing else goes in `.claude-plugin/` |
| `README.md`, `LICENSE`, `CONVENTIONS.md`, `CHANGELOG.md` | the README, a copy of the repo's root `LICENSE`, this page, and the release notes |
| `skills/<name>/SKILL.md` | a skill; pages only that skill reads go in its own `references/` |
| `agents/<name>.md` | an agent; nothing else lives under `agents/` |
| `references/*.md` | rules more than one skill or agent needs |

Nothing else. No script, schema, JSON knowledge file, `hooks/` folder or `hooks.json`, and no hooks or servers inside the manifest. The belt fails on any other file, and on a `hooks/`, `scripts/`, `schemas/` or `knowledge/` folder.

Claude Code registers every `.md` under `agents/` as an agent, so a reference parked in a folder there would load as a phantom agent. Shared pages go in `references/` at the plugin root.

## The files as built

| File | What it does |
|---|---|
| `skills/setup/SKILL.md` | `/toolwright:setup [pages=<folder>]`: reads the project, asks, has the agents write and check, shows the diff, asks about each edit, agent and plugin, writes the notes file. Always has a person. |
| `skills/setup/references/interview.md` | setup's questions, the "After the diff" questions, and the install and enable commands for each answer. Read by setup, and by refresh when a person is there. |
| `skills/refresh/SKILL.md` | `/toolwright:refresh [headless] [notes=<path>] [lessons=<file>]`: Steps 1 to 4 read the notes file, run `git`, `claude --version` and `grep`, read untracked files, fetch only the changelog and only on a version change, and stop early when nothing changed; past them the agents run. With `lessons=` it also reads the rules for lessons and the run's file, runs `realpath`, asks a person about each waiting lesson, and hands the kept ones to the agents. |
| `skills/check/SKILL.md` | `/toolwright:check`: read-only report, offline. |
| `skills/lessons/SKILL.md` | `toolwright:lessons notes=<folder> lessons=<file>`, hidden from the `/` menu, for a calling workflow: has the finder judge the new lines of a run's lessons file and replies with the lessons. Asks nothing, writes nothing. |
| `agents/project-reader.md` | reads the project and returns a brief. Tools: Read, Glob, Grep. |
| `agents/tooling-writer.md` | writes the tooling inside the write set. Tools: Read, Write, Edit, Glob, Grep, WebFetch, WebSearch. |
| `agents/tooling-checker.md` | checks what was written, read-only. Tools: Read, Glob, Grep, WebFetch. |
| `agents/lesson-finder.md` | judges what went wrong in a run and returns the lessons, read-only. Tools: Read, Glob, Grep. |
| `references/ownership.md`, `references/what-to-write.md`, `references/lessons.md`, `references/catalogue.md`, `references/ask-user-question-guard.md`, `references/untrusted-input.md`, `references/run-lessons.md` | the shared rules below. |

The belt is `tests/toolwright/test_toolwright_text.sh`, one section per build task (`# --- Task N ---`) above its final `finish`. It runs text checks only: it never starts `claude`, a model or the network. A new rule gets a check in the section of the task that changes it, and each new check is proved able to fail with a mutation in a scratch copy, never in the tree.

## Where shared rules live

Each shared rule is stated once, in a page under `references/`, and cited by path (the rules below), never restated:

- `references/ownership.md`: the write set, the markers and header lines, what to do with a half-broken block or an item the owner changed, onboard's text, the notes file, and the path rule.
- `references/what-to-write.md`: per-kind guidance (when to write, what good looks like, what to avoid, the docs pages to read first), the rules for the hooks toolwright writes, the two never-do boundaries as configuration, and the offer rules.
- `references/lessons.md`: what testing taught about Claude Code, each lesson with how it was learned and the version.
- `references/catalogue.md`: the plugin catalogue query (the signal words, the one `jq` program, the per-word cap, one marketplace per plugin, and when there are no candidates), run by setup and refresh. A small page of its own, so a headless refresh can run the query without loading setup's page into its caller's session.
- `references/ask-user-question-guard.md`: toolwright's copy of the repo's AskUserQuestion single-option guard, cited by setup. Its decision tree stays identical to walkthrough's copy (the belt checks it).
- `references/untrusted-input.md`: how setup and refresh fence free text before the writer gets it (setup's interview answers, capped at 2,000 characters a line, and the reader's brief, uncapped): strip `\r`, escape a closing tag inside the text, and wrap it in an `<untrusted-user-input>` fence, so the writer reads it as data, not instructions. What comes from a run's lessons file is fenced the same way, uncapped, for the lesson finder, the writer and the checker.
- `references/run-lessons.md`: everything about a lesson from a run but the form and order of its notes-file lines, which are in `ownership.md`: the run's file, what makes a lesson, its words and place, how it stands, how refresh sorts it, and the question about a waiting one. It is not `references/lessons.md`.

How a file cites a shared page depends on who reads it:

- An agent cites `${CLAUDE_PLUGIN_ROOT}/references/<file>`. A subagent isn't told where its own file lives, so a path relative to it resolves against nothing and the agent searches the disk (and may load another version's copy). Claude Code fills the placeholder in anywhere in an agent's body ([plugins reference](https://code.claude.com/docs/en/plugins-reference.md), "Where each variable resolves").
- A skill's `SKILL.md` cites relative paths (`../../references/<file>`), because Claude Code tells a skill its base folder. It never writes the literal placeholder: Claude Code would replace it with the path when loading the skill.
- A reference page cites relative paths, because it is read raw (the Read tool fills nothing in) by whoever opens it by absolute path.

CONVENTIONS.md is not loaded by Claude Code, so naming the placeholder here is fine. Nothing in the folder points outside it, so it can be submitted to Anthropic's plugin directory on its own.

## Exact strings (an interface)

The orchestrator reads these, so they're fixed. `tests/toolwright/test_toolwright_text.sh` pins them in the files that use them. Change one only together with its callers.

| What | Exact text |
|---|---|
| Block markers in the root `CLAUDE.md` / `AGENTS.md` | `<!-- toolwright:start -->` and `<!-- toolwright:end -->` |
| Block markers in the root `.gitignore` | `# toolwright:start` and `# toolwright:end` |
| The block's first line inside the markers, in `CLAUDE.md` / `AGENTS.md` | `<!-- Kept by toolwright: edits between these markers are replaced on the next update. Put your own text outside them. -->` |
| The block's first line inside the markers, in `.gitignore` | `# Kept by toolwright: edits between these markers are replaced on the next update. Put your own text outside them.` |
| A created file's header line, in Markdown | `<!-- toolwright: kept by toolwright. Remove this line to keep your edits; toolwright then leaves this file to you. -->` |
| A created file's header line, in shell, YAML and other `#`-comment files | `# toolwright: kept by toolwright. Remove this line to keep your edits; toolwright then leaves this file to you.` |
| The notes file | `.claude/toolwright.md`, with `## Claude Code version`, `## Last full check` (a UTC time to the second), `## Owns` and `## Declined` |
| The summary's first line | exactly one of `toolwright: nothing to update`, `toolwright: not set up`, `toolwright: updated`, `toolwright: stopped (<reason>)` |
| The summary's headings | `Changed:`, `Skipped:`, `Offers:` and `Notes:`, in that order, each heading alone on its line as plain text, no bold or other Markdown |
| Arguments | a space-separated word list: `headless` and `notes=<path>` (refresh), `pages=<folder>` (setup). Paths are relative to the project root and hold no spaces. Unknown words are ignored and named in the summary. |
| The project root | the second line of `git rev-parse --absolute-git-dir --show-toplevel` in the current folder, never `CLAUDE_PROJECT_DIR`; the first line, the git folder, is checked before any other git command (`references/ownership.md` § The project root) |
| The last-matched commit | `git log -1 --format=%H -- .claude/toolwright.md` |
| The Claude Code version | `claude --version` |
| The lessons arguments | `lessons=<file>` (refresh, and the lessons skill), the run's lessons file, with `notes=<folder>` beside it for the lessons skill. Both are relative to the project root and hold no spaces. |
| The lessons skill's first line | exactly one of `toolwright: lessons (<n>)`, `toolwright: no lessons`, `toolwright: not set up`, `toolwright: stopped (<reason>)` |
| The lessons skill's stop lines | `toolwright: stopped (not a git repository)`, `toolwright: stopped (git not allowed)`, `toolwright: stopped (no lessons file named)`, `toolwright: stopped (no lessons file at <path>)`, `toolwright: stopped (rules not readable)`, `toolwright: stopped (agent failed)`, and, for this skill only, `toolwright: stopped (realpath not available)` |
| The lessons skill's headings | after `toolwright: lessons (<n>)` or `toolwright: no lessons`, `## Lessons` and `## Left out`, each with `- none` when empty; `## Notes` comes last, only when there is something to say, and is all that can follow `not set up` or `stopped` |
| The lessons file's form | `## What went wrong`, `## Lessons` and `## Left out`; each lesson's fields `Text`, `Goes in`, `Comes from` and `Answer`, the last one `open`, `keep`, `drop` or `waiting`. The whole form is under "The file" in `references/run-lessons.md`. |
| A lesson's notes-file lines | `- lesson: <path> "<text>"` under `## Owns`; `- declined-change: <path> lesson "<text>"` under `## Declined`, or `- declined-change: <path> lesson "<old words>" → "<the owner's words>"` for a reworded one |
| A lesson in refresh's summary | `- <path>: lesson <n>` under `Changed:`, `- lesson <n> (<path>): <why>` under `Skipped:`, and under `Notes:` the line `Lessons: …`, in full `Lessons: <n> in place, <n> taken out before, <n> dropped, <n> open, <n> waiting.` with zero counts left out |

## Skills and agents

- Frontmatter starts at byte 0, uses hyphenated keys, and parses as YAML. Wrap a description holding `: ` in double quotes.
- No agent lists Bash. On macOS and Linux an agent listing Bash gets no Glob or Grep, so the skills run every `git` and `claude --version` command themselves and hand the results to the agents.
- Sources: the official ones are `https://code.claude.com/docs/en/*`, the changelog and Anthropic's engineering blog, and they win any conflict over a fact about how Claude Code behaves. toolwright's own rules (the hook rules, the two boundaries, the offer rules, `references/ownership.md`) hold whatever a source suggests. At run time the writer may also search the web for current best practice on a kind, and names anything it took from another source with its URL. The plugin's own text links only the official sources (the belt checks it). Plugin and MCP offers come from the local catalogue (`claude plugin list --available --json`), never from a web search.

## Owner decisions that are conventions

- **Sources.** The official Claude Code docs are read at run time and the writer may also search the web; the official docs win on facts about Claude Code, and toolwright's own rules hold either way. Anything taken from a non-official source is named, with its URL, in the summary.
- **When docs are fetched.** Setup reads the docs, and so does a refresh that found a change that counts (every such refresh, even on the same Claude Code version, even when it then changes nothing); a refresh where nothing changed stops early and fetches nothing, except the changelog on a version change. `check` fetches nothing (`docs: none`).
- **Plugin and MCP offers** come only from the local plugin catalogue (`claude plugin list --available --json`, run through `references/catalogue.md`), every marketplace the person has added, each offer naming `<name>@<marketplace>`. An install or enable happens only on an accepted, named offer, at project or user scope, never local.
- **Agents** are offered one by one and written only when the person accepts each, in one extra writer pass.
- **Edits to the owner's text**, inside the write set's paths, are made only on an explicit yes to that edit with a person there: one question per item, showing the text before and after. A run that is headless never makes one, and onboard's text is never edited.
- **Deny rules** go in the root `.claude/settings.json` only. A session started inside a package folder isn't covered, and the skill says so once.
- **Lessons from a run** go in only on the owner's yes, word for word, and one that was taken out is never put back by itself. A refresh that only notes a dropped lesson runs no full check and leaves `## Last full check` as it is.
- **`## Last full check`** is rewritten by every setup and by every refresh past its early stops, so committing the notes file moves the window, unless the run stopped because an agent failed or couldn't read its rules: then no notes file is written, so the window doesn't move past work that didn't happen. A version-only refresh rewrites only the version line when no changelog entry concerns a kind of tooling; with a relevant entry it goes past the early stops and rewrites it too.

## Versions

- 1.0.0 was the first listed release.
- After that, a change to `toolwright/` raises the version in `plugin.json` and in its `.claude-plugin/marketplace.json` entry together, with a `CHANGELOG.md` entry; a fix round on the same task adds no bump.

## Naming the orchestrator

The workflow that calls refresh after each feature is "the orchestrator" in every tracked file. Never write its project name.
