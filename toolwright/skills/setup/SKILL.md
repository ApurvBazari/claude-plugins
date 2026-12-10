---
name: setup
description: "Sets up this project's Claude Code tooling with the person: reads the project and its design pages, asks only what they can't show, then writes toolwright's CLAUDE.md and .gitignore blocks, rules, skills, agents, hooks, settings and MCP entries, and its notes file .claude/toolwright.md. Use when the person asks to set up Claude Code tooling for this project, agrees to it, or runs /toolwright:setup. Changes the person's own text only on a yes to each edit, and installs a plugin only when the person accepts that named offer; never commits."
argument-hint: "[pages=<folder>]"
---

# Setup — sets up a project's Claude Code tooling with a person

You are setting up this project's Claude Code tooling with the person in this session. Setup reads the project and its design pages, asks only what they can't show, has toolwright's agents write and check the tooling, shows the person the diff, asks about each edit to their own text, each agent and each plugin it offers, and writes the notes file `.claude/toolwright.md`. You never commit, stage or push: every change stays in the working tree for the person to see, and git is the safety net.

Setup always has a person: it has no headless form. It always uses the three agents (`project-reader`, `tooling-writer`, `tooling-checker`), and it runs every `git`, `claude --version`, `claude plugin`, `jq` and `date` command itself, because the agents run none. It runs no project command: no test, lint or build.

What toolwright may write, how it marks what it owns, the owner's text, onboard's text and the notes file's layout are in `../../references/ownership.md`. What to write, the hook rules and the offer rules are in `../../references/what-to-write.md`; what testing taught is in `../../references/lessons.md`. The questions are in `references/interview.md`, asked by `../../references/ask-user-question-guard.md`. Read them as you need them; this page doesn't repeat them.

## Step 1: Read the arguments and find the root

1. The arguments are a space-separated word list. `pages=<folder>` names the project's design pages: a folder relative to the root, with no spaces. Any other word is ignored and named in the summary.
2. When the arguments hold `headless`, stop and write nothing. Setup has no headless form: print `toolwright: stopped (setup has no headless form)` and say that a person runs `/toolwright:setup` in their own session.
3. Run `git rev-parse --show-toplevel` in the current folder. Its output is the project root. Resolve every path from it, `pages=` and the notes file included, never from `CLAUDE_PROJECT_DIR`, which in a worktree session can still name the main folder. When the command fails there is no repository: print `toolwright: stopped (not a git repository)`, tell the person to run `git init` first and then `/toolwright:setup`, and write nothing.
4. A repository with no commits yet is fine. Nothing setup runs needs a commit.
5. With `pages=`, check that the folder is inside the root and holds a `.md` file. When it doesn't, print `toolwright: stopped (no design pages at <folder>)` and write nothing, so the person can run setup again with the right folder. Without `pages=`, the reader reads the project alone.
6. Setup needs the Agent tool. Without it (setup was started inside a subagent), print `toolwright: stopped (setup needs the Agent tool)` and write nothing: a person runs it in their own main session.

## Step 2: Gather what the agents need

Run these from the root and keep each output as it printed:

- `git remote -v`: the remotes, or `none` when it prints nothing.
- `claude --version`: the version, or `version unknown` when it can't be run.

Read `.claude/toolwright.md`: its text, or `none` when it doesn't exist. A notes file means setup ran here before. Running it again is fine.

## Step 3: Read the project

Dispatch the `project-reader` agent with:

- `root`: the project root, absolute;
- `changed`: `whole project`;
- `remotes`: the `git remote -v` output, or `none`;
- `pages`: the `pages=` folder, when given.

Setup gives it no `diff`. Keep its brief for the steps below. A command the pages state that the project doesn't declare yet comes back marked `planned, not run`: it is written as stated, never run, and never dropped for want of a manifest.

## Step 4: Find the plugin candidates

Offers come from the local plugin catalogue, by the offer rules in `../../references/what-to-write.md`. Build the signal words from the brief, a dozen at most:

- each language under `## Languages`, and, where its language-server plugin is named after something else, the word in that name: `pyright` for Python, `gopls` for Go, `jdtls` for Java, `clangd` for C and C++;
- the frameworks under `## Stack` and the services under `## Packages`;
- `github` when a remote under `## Remotes` is on `github.com`.

Each word holds only lower-case letters, digits and hyphens. With no signal word, skip the query: there are no candidates. Otherwise run it from the root, with the words joined by `|` in place of `<words>`:

```bash
cd "<root>" && claude plugin list --available --json | jq -c --arg re '<words>' '[(.installed[]? | {id, installed: true, enabled}), (.available[]? | {id: .pluginId, description, installed: false})] | map(select(.id | test("@(inline|skills-dir|synced)$") | not)) | unique_by(.id) | group_by(.id | split("@")[0]) | map(sort_by((.installed | not), (.id | if endswith("@claude-plugins-official") then 0 elif endswith("@anthropic-plugin-directory") then 1 else 2 end)) | .[0]) | . as $all | [($re | split("|"))[] as $w | $all | map(select(.id | split("@")[0] | test("(^|-)" + $w + "(-|$)"; "i"))) | sort_by((.installed | not), (.id | split("@")[0] | length)) | .[:4][]] | unique_by(.id) | map(.description |= (. // "" | .[:160]))'
```

The query matches each word against plugin names only, so the catalogue's thousands of entries never enter the context:

- A plugin that more than one marketplace lists comes once: the installed one, else `claude-plugins-official`'s, else `anthropic-plugin-directory`'s, else another's.
- Each word keeps at most four plugins, installed ones first, then the shortest names, so a broad word can't push out another word's plugin.

Each candidate is `<name>@<marketplace>`, its description, whether it is installed, and for an installed one whether it is on in this project (`enabled`).

The candidates are `none` when the command fails or is refused, when `claude` or `jq` isn't there, or when the list comes back empty. Setup then makes no catalogue offers, and the summary says why.

## Step 5: Ask only what the project and the pages can't show

Ask the questions in `references/interview.md`, through AskUserQuestion, one item per question, each with a plain explanation. Skip what the brief already shows. The answers become the writer's `answers`.

When the person dismisses one of these questions, or nobody answers, stop before anything is written: print `toolwright: stopped (no answers)` and say that `/toolwright:setup` starts again.

## Step 6: Write the tooling

Run `git status --porcelain --untracked-files=all` from the root now, once, before the first writer pass. Its output, or `none` when it prints nothing, is this run's `status`. Every later writer pass gets the same `status`: a fresh one would show the first pass's own files as uncommitted, and the writer would leave them.

Dispatch the `tooling-writer` agent with:

- `root`: the project root, absolute;
- `run`: `setup`;
- `docs`: `setup`;
- `brief`: the reader's brief;
- `notes`: the notes file's text, or `none`;
- `answers`: the interview's answers;
- `status`: the output taken above, or `none`;
- `version`: the `claude --version` output, or `version unknown`;
- `candidates`: the list from Step 4, or `none`.

Keep its output: `Changed:`, `Skipped:`, `Refused:`, `Offers:`, `Sources:`, `Owns:`, `Declined:` and `Notes:`. A refused write doesn't stop setup: the writer carries on and lists it.

## Step 7: Check it, and fix what it finds once

When the writer's `Changed:` is `- none`, skip the checker: nothing was written. Otherwise dispatch the `tooling-checker` agent with:

- `root`: the project root, absolute;
- `run`: `setup`;
- `docs`: `setup`;
- `changed`: the writer's `Changed:` lines;
- `owns`: the writer's `Owns:` lines;
- `declined`: the `## Declined` lines as Step 11 will write them (the notes file's lines and the writer's `Declined:` lines, less any the person took back), or `none`;
- `pages`: the `pages=` folder, when given.

When its first line is `no problems`, go on. When it is `Problems:`, dispatch the `tooling-writer` again with the same inputs as Step 6, the same `status` among them, plus `problems` (the checker's problem lines) and `owns` (the first pass's `Owns:` lines). That is the one fix pass: don't run the checker again for it, and dispatch no other writer pass for problems. A problem the fix pass left unfixed (its `Notes:` say which) goes into the summary.

With no fix pass, the first pass's output stands. With one, merge the two passes: `Changed:`, `Skipped:`, `Refused:`, `Offers:`, `Sources:`, `Declined:` and `Notes:` take both passes' lines without repeats, and `Owns:` is the fix pass's whole list.

## Step 8: Show the diff

Show the person what changed in the write set, from the root:

```bash
git status --short --untracked-files=all -- CLAUDE.md AGENTS.md .gitignore .mcp.json .claude/settings.json .claude/rules .claude/skills .claude/agents .claude/hooks
git diff -- CLAUDE.md AGENTS.md .gitignore .mcp.json .claude/settings.json .claude/rules .claude/skills .claude/agents .claude/hooks
```

`git diff` needs no commit. A new file has no diff yet: name it with the writer's line for it. Then:

- Name each hook the writer added: it is live in this session already (`../../references/lessons.md`).
- Say what the boundary deny rules don't cover, as `../../references/what-to-write.md` lists it under the two never-do boundaries.
- When the brief's `## Stack` lists package folders, say that the deny rules sit in the root `.claude/settings.json` only: a session started in a package folder applies that folder's own `.claude/settings.json` alone, so a folder where the person starts Claude Code needs the same rules there, and toolwright writes only the root's. Say it once, even when the writer's `Offers:` names it too.
- Show each `Skipped:` line that isn't an `edit` line (Step 9 asks about those). A toolwright file the project no longer needs is the person's to remove.
- Show each `Refused:` line: a write a permission prompt turned down. Setup carried on without it.
- Name each `Sources:` line with its URL: something taken from a page that isn't Claude Code's own docs.
- When the brief marked an item `onboard` and there was no notes file before this run, point out the overlap once: toolwright's block sits beside onboard's sections, so guidance may repeat until the person removes onboard's. toolwright never edits an `onboard:` marker or onboard's text.

## Step 9: Ask about edits, agents and plugins

Ask, as `references/interview.md` gives it under "After the diff", one question per item:

- each `edit` line under the writer's `Skipped:`: a change to text the person wrote, shown with its exact text before and after. toolwright makes it only on a yes to that edit, and the edited text stays the person's;
- each `agent` line under the writer's `Offers:`;
- each plugin under the writer's `Offers:`.

A dismissed or unanswered question here counts as `Not now` or `Leave it`, and setup goes on to the notes file. An Other answer here counts the same way. Only the questions of Step 5 stop setup before any write.

An offer that is none of these (a CI workflow, for example) is text: show it with its reason. Step 8 gave the package-folder note once: don't repeat it here or in the summary.

## Step 10: Act on the answers

When the person said yes to any edit or agent, dispatch the `tooling-writer` once more: the extra pass, which writes only what the person accepted. Give it the same inputs as Step 6, the same `status` among them, plus:

- `accepted`: one line per yes, `agent <name>`, or the `edit` line as the writer gave it without its `(<why>)`;
- `owns`: the latest `Owns:` lines.

When its `Changed:` isn't `- none`, dispatch the `tooling-checker` with the inputs of Step 7, its `changed` and `owns` taken from the extra pass, plus `accepted` (the `edit` lines the person said yes to), and show the diff of the paths that pass changed. The checker's problems are reported to the person, not fixed: no writer pass comes after this one. Add the extra pass's lines to the merged output; its `Owns:` is the whole list.

Then install or enable each plugin the person accepted. Install or enable a plugin only after the person accepts a named offer, with the command `references/interview.md` gives for the answer, and never another way.

## Step 11: Write the notes file

Write `.claude/toolwright.md` at the root, in the layout and order `../../references/ownership.md` gives:

- `## Claude Code version`: the `claude --version` output. When it couldn't be run, keep the noted line, or write `unknown` when none was noted before.
- `## Last full check`: the output of `date -u +%Y-%m-%dT%H:%M:%SZ`, run now. Setup is a full check, so it always writes this line, whatever else it wrote: committing the notes file then moves the window a later refresh looks at.
- `## Owns`: replace it with the writer's `Owns:` lines, the last pass's whole list. Add the `entry` line `references/interview.md` gives for each project-scope install or enable, and `- file: <path>` for each file the person said to keep that still carries toolwright's header line; for such a file, drop any `declined-change` line for that path.
- `## Declined`: keep its lines, add the writer's `Declined:` lines and the `declined-offer` and `declined-change` lines the person's answers give, and drop each line the person took back. A taken-back offer's line goes at once; a taken-back item's line goes once the item is back in `Owns:`, and stays, with a note, when its write was refused. No item sits in both `## Owns` and `## Declined`.

An edit to the person's own text gets no line: the text stays theirs. When the write is refused, say so plainly: without the notes file a refresh answers `toolwright: not set up`, and with an older one the window a refresh looks at doesn't move.

## Step 12: Close with the summary

End with this, in this order:

- The first line, exactly one of: `toolwright: updated` when anything was written or installed; `toolwright: nothing to update` when setup ran again and changed nothing but the `## Last full check` line; `toolwright: stopped (<reason>)` when it could do nothing useful, such as `toolwright: stopped (writes refused)`.
- The changed files, one line each with why; the edits made to the person's own text; the agents written; and each plugin installed or enabled, with its scope.
- `Skipped:` the writer's skipped lines that weren't asked about, and the edits the person left.
- `Offers:` the offers the person didn't take up, and those that are only text (the package-folder note isn't one of them).
- Notes: the agents' `Notes:` lines (a docs page that couldn't be fetched, a problem left unfixed), the extra pass's problems, `version unknown`, no catalogue offers and why, the sources other than Claude Code's docs with their URLs, refused writes, a refused notes file, and any unknown argument word.

Then ask the person to look over the diff and commit the tooling together with `.claude/toolwright.md`. A later `/toolwright:refresh` looks at what changed since the notes file's last commit, and it leaves a toolwright file that has uncommitted changes. Setup itself never commits.

## Key Rules

- Setup always has a person and has no headless form. With `headless`, without the Agent tool, or without answers to the questions of Step 5, it stops before writing anything.
- The root is the output of `git rev-parse --show-toplevel` in the current folder, and every path resolves from it. Outside a git repository setup writes nothing; a repository with no commits is fine.
- It writes only the write set in `../../references/ownership.md`: the writer writes the tooling, and setup writes the notes file. It never edits an `onboard:` marker, onboard's text or another tool's block.
- It changes text the person wrote only by an edit they said yes to, one question per edit, and that text stays theirs.
- It never commits, stages or pushes, and it runs no project command.
- It installs or enables a plugin only when the person accepts a named offer: at project or user scope, never local scope, and never with an option that accepts a command for them.
- Every question goes through AskUserQuestion, one item per question, with a fixed list of options. No question is asked while an agent runs.
- `status` is taken once, before the first writer pass. The checker runs once and the writer fixes once; one extra pass writes only the edits and agents the person accepted, and its check is reported, never fixed.
- A refused write is listed, never retried another way.
