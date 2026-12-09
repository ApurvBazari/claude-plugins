# What toolwright may write, and how it marks what it owns

Every toolwright skill and agent follows this page. It is the one home of these rules: cite it, don't restate it.

The person's text is never overwritten. toolwright writes only in a short list of places, marks everything it owns, and leaves the rest alone. It never commits, so every change is a working-tree diff the person, or the orchestrator's own review, sees. Git is the safety net.

## The project root

The project root is the output of `git rev-parse --show-toplevel`, run in the current folder. Every path on this page, the notes file, the `notes=` and `pages=` arguments, and every read and write resolve against it.

Never resolve a path against `CLAUDE_PROJECT_DIR`, and never use it to find the root. A worktree run starts in the main folder and moves into its worktree, so `CLAUDE_PROJECT_DIR` can still name the main folder. A write resolved against it would land on another branch.

When `git rev-parse --show-toplevel` fails, there is no repository and no root. toolwright then writes nothing, because without git nobody can see or undo its changes. Refresh ends with `toolwright: stopped (not a git repository)`. A repository with no commits yet is fine: setup works there.

## The write set

toolwright writes only these paths. The list is fixed, and the orchestrator checks after each call that nothing outside it changed.

- root `CLAUDE.md` / `AGENTS.md`: its own marked block;
- root `.gitignore`: its own block;
- root `.mcp.json`: the entries it added;
- `.claude/settings.json`: the entries it added;
- `.claude/rules/**`, `.claude/skills/**`, `.claude/agents/**`, `.claude/hooks/**`: files it created;
- `.claude/toolwright.md`.

Never written: `CLAUDE.local.md`, `.claude/settings.local.json`, nested `CLAUDE.md`/`AGENTS.md`, `.github/**`, `docs/**`, any other path. Other paths under `.claude/` are neither read nor written.

What that means in practice:

- "Root" is the project root above. Guidance for one folder goes in a rule under `.claude/rules/` with `paths:`, never in a nested `CLAUDE.md`.
- The list is an allow-list, so it needs no other tool's name. Any folder or file under `.claude/` that isn't on it belongs to another tool.
- Inside the listed paths, toolwright may read the owner's files too, but it changes only what the list names: its block, its entries, its files.
- A CI workflow is at most an offer, because `.github/**` is never written. Git hooks (`.git/hooks`, husky) are outside the list too.

## Its marked blocks

toolwright keeps one block in the root `CLAUDE.md` or `AGENTS.md`:

```markdown
<!-- toolwright:start -->
<!-- Kept by toolwright: edits between these markers are replaced on the next update. Put your own text outside them. -->
...toolwright's guidance...
<!-- toolwright:end -->
```

And one block in the root `.gitignore`, with the same first line after `# `:

```gitignore
# toolwright:start
# Kept by toolwright: edits between these markers are replaced on the next update. Put your own text outside them.
...toolwright's lines...
# toolwright:end
```

- A marker counts only as a line of its own. The first line inside the markers is always the "Kept by toolwright" line above.
- Inside toolwright's markers is toolwright's. Each update replaces the whole block, an edit made inside it included, as its first line warns. No fingerprints are kept; git shows every replacement in the diff.
- The first time, the block is added at the end of the file, after a blank line. A file holding only other tools' text gets the block appended, never rewritten. When the file doesn't exist, toolwright creates it holding only the block.
- Text outside the markers is never rewritten, moved or reformatted. That includes another tool's marked block: any other `<!-- <name>:start -->` … `<!-- <name>:end -->` pair.

### A half-broken block

toolwright writes a block only when the file holds exactly one start marker and exactly one end marker, the start first. Anything else is a half-broken block: a start marker without an end marker, an end without a start, the end before the start, or two blocks.

With a half-broken block, toolwright never guesses where its text ends. It leaves the whole file as it is, adds no second block, and reports the file under `Skipped:` with what it found. The item stays in `## Owns`, so a later run picks it up once the markers are fixed.

## Files it created

A file toolwright creates carries one header line. In Markdown:

```markdown
<!-- toolwright: kept by toolwright. Remove this line to keep your edits; toolwright then leaves this file to you. -->
```

It is the first line of the file. In a file with frontmatter it is the first line after the closing `---`, because frontmatter must start at byte 0.

In a shell script, YAML, and any other file whose comments start with `#`, the same text follows `# `:

```bash
# toolwright: kept by toolwright. Remove this line to keep your edits; toolwright then leaves this file to you.
```

It is the first line, or the second after a `#!` line. toolwright creates no file that can't carry one of these two lines (JSON, for example).

- A created file is toolwright's while it carries its header line, as written, and is listed in `## Owns`. toolwright may then rewrite the whole file.
- Removing the header line hands the file to the owner. toolwright never writes it again.
- toolwright never writes over a file it didn't create. A file already at a path it would create is the owner's: report it under `Skipped:`.
- A file with the header but no `## Owns` line (the notes file lost it, or the file was copied in) is left alone and reported. A person running setup may be asked whether toolwright should keep it again.

## JSON entries it added

toolwright adds entries to the root `.mcp.json` and to `.claude/settings.json`. JSON holds no comments, so the notes file is the only record of what it added: one `entry` line each, with the value it wrote.

- An entry matches when its JSON pointer still resolves and holds the recorded value. For an item in an array (a `permissions.deny` rule, a hook group), the pointer names the array, and the entry matches when the array still holds an item equal to the recorded one. Positions don't count, because they move when someone adds an item.
- toolwright changes only entries that match. It never changes or removes an entry it didn't add, and it keeps the rest of the file as it is: the same keys, in the same order, with the same values.
- When the file doesn't exist, toolwright may create it holding only its entries.
- An unparseable `.claude/settings.json` or `.mcp.json` is never written, not even to fix it. Report it under `Skipped:` and keep its `## Owns` lines: what's in the file can't be known until it parses again.

## When the owner changed or removed an owned item

An owned item becomes the owner's when:

- a created file is gone, or its header line is gone or changed;
- a JSON entry no longer matches;
- both markers of a block are gone.

toolwright then never rewrites or recreates it, and reports it under `Skipped:`. Its line leaves `## Owns` and goes under `## Declined` as a `declined-change` (for example `- declined-change: .claude/rules/testing.md taken over by the owner`), so no later run adds it back. With a person there, setup may ask whether to take it back. Refresh never does.

## Everything else is listed, not changed

- Any other change toolwright would make to the owner's text is listed, not made: as a question to a person, or as a `Skipped:` line in a headless summary.
- Uncommitted changes that aren't toolwright's are never touched. In a file holding someone else's uncommitted changes, toolwright still changes only its own block or entries.

## onboard's text

In a project onboard set up, onboard's text is the owner's:

- sections between an `<!-- onboard:…:start -->` marker and its matching `<!-- onboard:…:end -->` marker;
- files with onboard's header: a first line such as `<!-- onboard v1.0.1 | Generated: 2026-04-14 -->`, or `# Generated by onboard` in a script.

toolwright never edits that text, never removes or moves an `onboard:` marker, and never takes over an onboard file. It adds its own block beside onboard's, so guidance may repeat until the owner removes onboard's. Setup may point out the overlap once. Until setup has run in such a project, refresh says `toolwright: not set up`.

## The notes file

`.claude/toolwright.md` is a short Markdown file toolwright keeps in the project. It is plain text Claude reads and rewrites, not a data format with a schema:

```markdown
# toolwright notes

## Claude Code version
2.1.340 (Claude Code)

## Owns
- block: CLAUDE.md
- gitignore-block: .gitignore
- file: .claude/rules/testing.md
- entry: .claude/settings.json /permissions/deny "Read(**/.env)"
- entry: .mcp.json /mcpServers/<name> <the server's object, as written>

## Declined
- declined-offer: <the plugin or MCP server, named as it was offered>
- declined-change: <path> <the proposed change, in a few words>
```

- `## Claude Code version`: one line, the output of `claude --version` as it printed, or `unknown` when it can't be run.
- `## Owns`: what toolwright owns, one item per line. `block` is its block in the root `CLAUDE.md` or `AGENTS.md`, `gitignore-block` its block in the root `.gitignore`, and `file` a file it created, each as `- <kind>: <path>`. `entry` is a JSON entry it added, as `- entry: <path> <json pointer> <value>`, the value as compact JSON on the same line.
- `## Declined`: what the person declined, one per line, so it isn't offered again. `declined-offer` is a plugin or MCP server; `declined-change` a proposed change, or an owned item the owner took over, with the path it touches. A declined item stays declined until the person asks for it; then its line goes.
- Paths are relative to the project root and hold no spaces. Keep items in a steady order (by kind, then path), so the diff shows only real changes. A run that changes nothing, the version line included, leaves the file as it is.

The notes file holds no commit id. The commit the tooling was last matched to is the last commit that changed this file:

```bash
git log -1 --format=%H -- .claude/toolwright.md
```

The caller commits the notes file with the tooling, so this survives a squash merge, and two runs that land side by side don't clash on a commit line. When there is no such commit (the file was never committed, there is no history, or the clone is shallow), refresh reads the whole project and says so in its summary. Known cost: when refreshes stop early and leave the file unchanged, the window since that commit grows, and later refreshes look at a longer `git diff --stat`.

## Never

- stage, commit or push;
- install anything unless a person accepted a named offer;
- ask a question in a headless run;
- touch another tool's marked block, or onboard's text;
- resolve a path against `CLAUDE_PROJECT_DIR`;
- write outside the write set, or read other paths under `.claude/`.
