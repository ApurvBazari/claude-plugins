# What toolwright may write, and how it marks what it owns

Every toolwright skill and agent follows this page. It is the one home of these rules: cite it, don't restate it.

toolwright never overwrites the person's text: it changes that text only by an edit the person said yes to, one at a time. It writes only in a short list of places, marks everything it owns, and leaves the rest alone. It never commits, so every change is a working-tree diff the person, or the orchestrator's own review, sees. Git is the safety net.

## The project root

The project root is the second line of `git rev-parse --absolute-git-dir --show-toplevel`, run in the current folder. toolwright resolves its own reads and writes from it: the root itself, the notes file, the `pages=` and `notes=` arguments, and every path in the write set.

During a run, toolwright never takes the root or any of those paths from `CLAUDE_PROJECT_DIR`. A worktree run starts in the main folder and moves into its worktree, so `CLAUDE_PROJECT_DIR` can still name the main folder, and a write resolved against it would land on another branch.

That rule is about where toolwright reads and writes while it runs. A hook command toolwright writes into `.claude/settings.json` is a different matter: the hook runs later, in the person's own sessions, and may name its script through `${CLAUDE_PROJECT_DIR}`, the form the hooks docs give. The hook guidance in `what-to-write.md` says how hooks name their scripts.

The first line is the git folder, and a skill looks at it before it runs any other git command. A clone can hold an ordinary folder laid out like a git repository; git started inside it takes it for the repository and obeys its settings, which can run programs on `git status`, `git diff` or `git log`. When the current folder, by its real path, is a folder named `.git` or inside one, or holds a line break, a tab or another character you can't see (it may show as a code such as `&#13;`), or when the first line neither ends in `/.git` nor holds `/.git/`, and is the current folder or a folder above it by its real path, or when git prints anything but two lines, fails or never answers, run no other git command, and stop as the skill does outside a repository.

- In the project's own repository the git folder ends in `/.git`, or holds `/.git/` for a linked worktree or a submodule. A repository that keeps its git folder somewhere else has neither, but that folder isn't the current one or above it.
- A clone can't hold a folder named exactly `.git`, but it can hold one whose name adds a character you can't see, such as a carriage return. Git's first line then looks like a real git folder, so the text test can't tell them apart. A real project never runs from inside a folder named `.git`, so the current folder settles it, and a project kept inside one stops too. The same hidden character works on any folder's name, where it defeats the folder comparison: below such a folder, the current folder can show it as a code such as `&#13;` while git's line doesn't show it at all. A real project's path essentially never holds one, so a current folder whose path does stops too.
- The git folder is asked for first, and exactly two lines are expected, because the look-alike's settings choose the second answer: its work tree's path can hold line breaks, and one of those lines can end in `/.git`.
- The command stays one plain `git rev-parse`, because Claude Code refuses a shell loop, and can refuse `git -C`, when nobody is there to ask. The time limit is there because a look-alike can point git at a file that never ends, and git reads it into memory.

When `git rev-parse --absolute-git-dir --show-toplevel` fails, there is no repository and no root. toolwright then writes nothing, because without git nobody can see or undo its changes. Refresh ends with `toolwright: stopped (not a git repository)`. A repository with no commits yet is fine: setup works there.

## The write set

toolwright writes only these paths. The list is fixed, and the orchestrator checks after each call that nothing outside it changed.

- root `CLAUDE.md` / `AGENTS.md`: its own marked block;
- root `.gitignore`: its own block;
- root `.mcp.json`: the entries it added;
- `.claude/settings.json`: the entries it added;
- `.claude/rules/**`, `.claude/skills/**`, `.claude/agents/**`, `.claude/hooks/**`: files it created;
- `.claude/toolwright.md`.

Inside these paths, toolwright changes only what each line names, or an edit the person said yes to (setup or a refresh with a person; never headless), as "Changes to the owner's text" below says. The paths stay the same: the list still bounds every write.

Never written: `CLAUDE.local.md`, `.claude/settings.local.json`, nested `CLAUDE.md`/`AGENTS.md`, `.github/**`, `docs/**`, any other path. Other paths under `.claude/` are neither read nor written.

What that means in practice:

- "Root" is the project root above. Guidance for one folder goes in a rule under `.claude/rules/` with `paths:`, never in a nested `CLAUDE.md`.
- The list is an allow-list, so it needs no other tool's name. Any folder or file under `.claude/` that isn't on it belongs to another tool.
- Inside the listed paths, toolwright may read the owner's files too, but it changes only what the list names: its block, its entries, its files, or an edit the person said yes to (setup or a refresh with a person; never headless).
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
- Inside toolwright's markers is toolwright's. Each update replaces the whole block, an edit made inside it included, as its first line warns. No fingerprints are kept; git shows every replacement in the diff. A lesson from a run is the one exception, in the block and in a rule file toolwright created: one that the owner took out stays out, and one they reworded keeps their words (`run-lessons.md`, "Before anything is rewritten").
- Text outside the markers is never rewritten, moved or reformatted, apart from an edit the person said yes to (setup or a refresh with a person; never headless). Another tool's marked block, any other `<!-- <name>:start -->` … `<!-- <name>:end -->` pair, is never touched, even after a yes.

### The three states of a block

Before it writes, toolwright counts its own marker lines in the file. A file that doesn't exist has none. Then the file is in one of three states:

- **No marker.** If the block is in neither `## Owns` nor `## Declined`, toolwright adds it at the end of the file, after a blank line. A file holding only other tools' text gets the block appended, and the other tools' text stays as it is. A file that doesn't exist is created holding only the block. If the block is in `## Owns`, the owner took it over: see "When the owner changed or removed an owned item" below. If it is in `## Declined`, it stays out.
- **Exactly one start marker and one end marker, the start first.** toolwright replaces the block.
- **Anything else with at least one marker** is a half-broken block: a start marker without an end marker, an end without a start, the end before the start, or two blocks. toolwright never guesses where its text ends. It leaves the whole file as it is, adds no second block, and reports the file under `Skipped:` with what it found. The item stays in `## Owns`, so a later run picks it up once the markers are fixed.

## Files it created

A file toolwright creates under `.claude/rules/**`, `.claude/skills/**`, `.claude/agents/**` or `.claude/hooks/**` carries one header line. In Markdown:

```markdown
<!-- toolwright: kept by toolwright. Remove this line to keep your edits; toolwright then leaves this file to you. -->
```

It is the first line of the file. In a file with frontmatter it is the first line after the closing `---`, because frontmatter must start at byte 0.

In a shell script, YAML, and any other file whose comments start with `#`, the same text follows `# `:

```bash
# toolwright: kept by toolwright. Remove this line to keep your edits; toolwright then leaves this file to you.
```

It is the first line, or the second after a `#!` line. In those four folders toolwright creates no file that can't carry one of these two lines (a JSON file, for example).

The header is only for those four folders, and only those files are a `file` in the notes file. Every other path toolwright may create carries no header and is tracked its own way:

- a root `CLAUDE.md`, `AGENTS.md` or `.gitignore` holds toolwright's block, listed as a `block` or `gitignore-block`;
- a `.claude/settings.json` or `.mcp.json` holds no comments, so each entry toolwright added is listed as an `entry`;
- the notes file is always toolwright's and isn't listed.

- A created file is toolwright's while it carries its header line, as written, and is listed in `## Owns`. toolwright may then rewrite the whole file.
- Removing the header line hands the file to the owner. toolwright never writes it again, apart from an edit the person said yes to (setup or a refresh with a person; never headless). That is all the header's "toolwright then leaves this file to you" allows.
- toolwright never writes over a file it didn't create, apart from an edit the person said yes to (setup or a refresh with a person; never headless). A file already at a path it would create is the owner's: report it under `Skipped:`.
- A file with the header but no line under `## Owns` (the notes file lost it, or the file was copied in) is left alone and reported. A person running setup may be asked whether toolwright should keep it again.

## JSON entries it added

toolwright adds entries to the root `.mcp.json` and to `.claude/settings.json`. JSON holds no comments, so the notes file is the only record of what it added: one `entry` line each, with the value it wrote.

- An entry matches when its JSON pointer still resolves and holds the recorded value. For an item in an array (a `permissions.deny` rule, a hook group), the pointer names the array, and the entry matches when the array still holds an item equal to the recorded one. Positions don't count, because they move when someone adds an item.
- toolwright changes only entries that match. It never changes or removes an entry it didn't add, apart from an edit the person said yes to (setup or a refresh with a person; never headless), and it keeps the rest of the file as it is: the same keys, in the same order, with the same values.
- When the file doesn't exist, toolwright may create it holding only its entries. This is how a new project gets its `permissions.deny` rules.
- An unparseable `.claude/settings.json` or `.mcp.json` is never written, not even to fix it. Report it under `Skipped:` and keep its `## Owns` lines: what's in the file can't be known until it parses again.

## When the owner changed or removed an owned item

An owned item becomes the owner's when:

- a created file is gone, or its header line is gone or changed;
- a JSON entry no longer matches;
- a block listed in `## Owns` has no marker left (the file holds neither marker, or is gone).

toolwright then never rewrites or recreates it, apart from an edit the person said yes to (setup or a refresh with a person; never headless), and reports it under `Skipped:`. Its line leaves `## Owns` and goes under `## Declined` as a `declined-change`, so no later run adds it back:

- for a JSON entry, the `declined-change` line keeps the `entry` line's path, pointer and value, so a later run knows the same entry: `- declined-change: .claude/settings.json /permissions/deny "Read(**/.env)"`;
- for a block or a file, it names the path and what happened: `- declined-change: .claude/rules/api.md taken over by the owner`.

With a person there, setup may ask whether to take it back. Refresh never does.

A lesson from a run changes hands on its own, while the file or block it stands in stays toolwright's: `run-lessons.md`, "Before anything is rewritten", says when its line moves and what is reported. Its `declined-change` line holds the path and the text: `- declined-change: CLAUDE.md lesson "Run the migration before the seed script."`.

## Changes to the owner's text

Any other change toolwright would make to text the owner wrote, inside the write set's paths, is a proposed edit:

- A headless run never makes it: it lists it as a `Skipped:` line.
- With a person there (setup, or a refresh without `headless`), toolwright asks about each proposed edit on its own, showing the exact text before and after, and makes exactly that edit only on the person's yes. It changes nothing else in that text.
- The edited text stays the owner's: it never enters `## Owns`, and git shows the edit in the diff.
- The person may decline an edit for good. It then becomes a `declined-change` line, so it isn't proposed again.
- onboard's text and another tool's marked block are never edited, even after a yes.
- toolwright proposes an edit only where it can make exactly that change: never in a file the run's `status` lists (one with uncommitted changes), and never for text that occurs more than once in its file.
- Uncommitted changes that aren't toolwright's are never touched. In a file holding someone else's uncommitted changes, toolwright touches nothing but its own block or entries.

## onboard's text

In a project onboard set up, onboard's text is the owner's:

- sections between an `<!-- onboard:…:start -->` marker and its matching `<!-- onboard:…:end -->` marker;
- the Markdown and script files onboard created, which carry onboard's header: a first line such as `<!-- onboard v1.0.1 | Generated: 2026-04-14 -->`, or `# Generated by onboard` in a script;
- in a JSON file carrying onboard's `_generated` field (`"_generated": {"by": "onboard", …}`), onboard's entries and that field.

toolwright never edits onboard's sections or files, never removes or moves an `onboard:` marker, and never takes over an onboard file. A JSON file with onboard's `_generated` field is shared, like a `CLAUDE.md` holding onboard's sections: toolwright adds and keeps only its own entries there, and never changes onboard's entries or the `_generated` field. toolwright adds its own block beside onboard's sections, so guidance may repeat until the owner removes onboard's. Setup may point out the overlap once. Until setup has run in such a project, refresh says `toolwright: not set up`.

## The notes file

`.claude/toolwright.md` is a short Markdown file toolwright keeps in the project. It is plain text Claude reads and rewrites, not a data format with a schema:

```markdown
# toolwright notes

## Claude Code version
2.1.340 (Claude Code)

## Last full check
2026-12-10T09:30:00Z

## Owns
- block: CLAUDE.md
- gitignore-block: .gitignore
- file: .claude/rules/dates.md
- file: .claude/rules/money.md
- file: .claude/rules/testing.md
- entry: .claude/settings.json /permissions/deny "Read(**/.env)"
- entry: .mcp.json /mcpServers/<name> <the server's object, as written>
- lesson: .claude/rules/dates.md "Store dates in UTC, and show them in the shop's own time zone."
- lesson: .claude/rules/money.md "Take a money amount from the digits that were sent, never from the parsed number: parsing rounds it."

## Declined
- declined-offer: <the plugin, MCP server or agent, named as it was offered>
- declined-change: .claude/rules/api.md taken over by the owner
- declined-change: .claude/rules/dates.md lesson "Store dates in UTC." → "Store dates in UTC, and show them in the shop's own time zone."
- declined-change: .claude/settings.json /permissions/deny "Bash(git push *--mirror*)"
- declined-change: CLAUDE.md lesson "Run the migration before the seed script."
```

- `## Claude Code version`: one line, the output of `claude --version` as it printed. When `claude --version` can't be run, the run treats the version as unchanged and its summary says "version unknown"; the noted line stays as it is. `unknown` is written only when no version was noted before.
- `## Last full check`: one line, the UTC time of the last full check, to the second, as `date -u +%Y-%m-%dT%H:%M:%SZ` prints it. A full check is setup, or a refresh that got past its early stops to its agents. Every full check rewrites this line, whatever else it wrote, so committing the notes file moves the window even when nothing else changed. An early stop never writes it. A run that stopped because an agent failed or couldn't read its rules writes no notes file at all, so the window doesn't move past work that didn't happen. It is a time, not a commit id.
- `## Owns`: what toolwright owns, one item per line. `block` is its block in the root `CLAUDE.md` or `AGENTS.md`, `gitignore-block` its block in the root `.gitignore`, and `file` a file it created under the four `.claude/` folders, each as `- <kind>: <path>`. `entry` is a JSON entry it added, as `- entry: <path> <json pointer> <value>`, the value as compact JSON on the same line. `lesson` is a lesson from a run (`run-lessons.md`), as `- lesson: <path> "<text>"`: the path is the file it stands in, and the text runs from the first quote to the last one on the line, so quotes inside it need nothing.
- `## Declined`: what the person declined, one per line, so it isn't offered again. `declined-offer` names a plugin, MCP server or agent as it was offered: `<name>@<marketplace>` for a plugin, `agent <name>` for an agent. `declined-change` is a proposed change (an edit to the owner's text among them), or an owned item the owner took over: for a JSON entry, `<path> <json pointer> <value>` as in its `entry` line; for an edit to the owner's text, `<path> "<before>" → "<after>"`, known by that path and text, never by the label it had in one run; for a lesson from a run, `<path> lesson "<text>"` when it was dropped or taken out, and `<path> lesson "<old words>" → "<the owner's words>"` when it was reworded, the first `" → "` on the line parting the two; otherwise `<path>` and the change in a few words. A declined item stays declined until the person asks for it; then its line goes. `run-lessons.md` says when the line of a lesson from a run goes.
- Paths are relative to the project root and hold no spaces.
- Order, so two runs never reorder lines (a reordered file is a change, and it moves the last-matched commit): the sections come as `## Claude Code version`, `## Last full check`, `## Owns`, `## Declined`; under `## Owns`, `block`, then `gitignore-block`, then `file`, then `entry`, then `lesson`; under `## Declined`, `declined-offer`, then `declined-change`. Within a kind, lines sort by path, then by the rest of the line, as plain text.
- A run that stops early leaves the file as it is: it writes no line, the version and the full-check time included.

The notes file holds no commit id. The commit the tooling was last matched to is the last commit that changed this file:

```bash
git log -1 --format=%H -- .claude/toolwright.md
```

The caller commits the notes file with the tooling, so this survives a squash merge, and two runs that land side by side don't clash on a commit line. When there is no such commit (the file was never committed, or there is no history), or the clone is shallow (`git rev-parse --is-shallow-repository` prints `true`, and the log could name the shallow boundary instead), refresh reads the whole project and says so in its summary. A full check always rewrites `## Last full check`, so once the caller commits the notes file, a change that needed no tooling stops counting. Known cost: when refreshes stop early, the file stays as it is and the window since that commit grows, so later refreshes look at a longer change list.

## Never

- stage, commit or push;
- install anything unless a person accepted a named offer;
- ask a question in a headless run;
- touch another tool's marked block, or onboard's text;
- change text the owner wrote, except an edit the person said yes to, with a person there;
- take the root, or a path it reads or writes during a run, from `CLAUDE_PROJECT_DIR`;
- write outside the write set, or read other paths under `.claude/`.
