# toolwright — Internal Conventions

Sets up a project's Claude Code tooling (setup, with a person) and keeps it current (refresh, a person or the orchestrator), reading today's Claude Code docs. It is made only of Markdown skills, agents and references. Claude does the work in its own session and in subagents; nothing in the folder runs as code.

## What the folder holds

| Path | What it is |
|---|---|
| `.claude-plugin/plugin.json` | the manifest, and the only file in `.claude-plugin/` |
| `README.md`, `LICENSE`, `CONVENTIONS.md` | the README, a copy of the repo's root `LICENSE`, and this page |
| `skills/<name>/SKILL.md` | a skill; pages only that skill reads go in its own `references/` |
| `agents/<name>.md` | an agent; nothing else lives under `agents/` |
| `references/*.md` | rules more than one skill or agent needs |

Nothing else. No script, schema, JSON knowledge file, `hooks/` folder or `hooks.json`, and no hooks or servers inside the manifest. The belt fails on any other file, and on a `hooks/`, `scripts/`, `schemas/` or `knowledge/` folder.

Claude Code registers every `.md` under `agents/` as an agent, so a reference parked in a folder there would load as a phantom agent. Shared pages go in `references/` at the plugin root.

## Where shared rules live

Each shared rule is stated once, in a page under `references/`, and cited by relative path, never restated:

- `references/ownership.md`: the write set, the markers and header lines, what to do with a half-broken block or an item the owner changed, onboard's text, the notes file, and the path rule.
- `references/what-to-write.md`: per-kind guidance (when to write, what good looks like, what to avoid, the docs pages to read first), the rules for the hooks toolwright writes, the two never-do boundaries as configuration, and the offer rules.
- `references/lessons.md`: what testing taught about Claude Code, each lesson with how it was learned and the version.
- `references/catalogue.md`: the plugin catalogue query (the signal words, the one `jq` program, the per-word cap, one marketplace per plugin, and when there are no candidates), run by setup and refresh. A small page of its own, so a headless refresh can run the query without loading setup's page into its caller's session.
- `references/ask-user-question-guard.md`: toolwright's copy of the repo's AskUserQuestion single-option guard, cited by setup. Its decision tree stays identical to walkthrough's copy (the belt checks it).

An agent cites a shared page one folder up from `agents/`; a skill's `SKILL.md` cites it two folders up. Nothing in the folder points outside it, so it can be submitted to Anthropic's plugin directory on its own.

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
| The summary's headings | `Skipped:` and `Offers:` |
| Arguments | a space-separated word list: `headless` and `notes=<path>` (refresh), `pages=<folder>` (setup). Paths are relative to the project root and hold no spaces. Unknown words are ignored and named in the summary. |
| The project root | `git rev-parse --show-toplevel` in the current folder, never `CLAUDE_PROJECT_DIR` |
| The last-matched commit | `git log -1 --format=%H -- .claude/toolwright.md` |
| The Claude Code version | `claude --version` |

## Skills and agents

- Frontmatter starts at byte 0, uses hyphenated keys, and parses as YAML. Wrap a description holding `: ` in double quotes.
- No agent lists Bash. On macOS and Linux an agent listing Bash gets no Glob or Grep, so the skills run every `git` and `claude --version` command themselves and hand the results to the agents.
- Sources: the official ones are `https://code.claude.com/docs/en/*`, the changelog and Anthropic's engineering blog, and they win any conflict over a fact about how Claude Code behaves. toolwright's own rules (the hook rules, the two boundaries, the offer rules, `references/ownership.md`) hold whatever a source suggests. At run time the writer may also search the web for current best practice on a kind, and names anything it took from another source with its URL. The plugin's own text links only the official sources (the belt checks it). Plugin and MCP offers come from the local catalogue (`claude plugin list --available --json`), never from a web search.

## Versions

- `plugin.json`'s version stays below 1.0.0 until the release; the owner's 1.0.0 is the release.
- Each task that changes `toolwright/` raises the patch version by one, in that task's commit; a fix round on the same task adds no bump.
- On its branch, toolwright isn't listed in `.claude-plugin/marketplace.json`. The PR that brings it to develop adds it there, with the CHANGELOG and the repo-wide docs.

## Naming the orchestrator

The workflow that calls refresh after each feature is "the orchestrator" in every tracked file. Never write its project name.
