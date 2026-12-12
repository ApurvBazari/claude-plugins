# Interview — what setup asks, and what each answer becomes

`/toolwright:setup` (`../SKILL.md`) asks these questions itself, in the person's session. It asks only what the project and its design pages can't show; the reader's brief has already read the rest. The gap questions come before the writer runs (Step 5); the questions about edits, agents and plugins come after the diff (Step 9). No question is asked while an agent runs.

## How to ask

- Use AskUserQuestion for every question, one item per question. Each option has a short label and a plain description of what choosing it does. Never ask with a numbered list in plain text.
- Up to four questions go in one AskUserQuestion call, each still one item.
- Every option list here is fixed, two to four options, so none of them hits the single-option limit. `../../../references/ask-user-question-guard.md` gives the rule for any question that comes to build its list from data.
- The person can always type their own answer as Other. On a gap question, before the writer runs, take it as written. On an edit, agent or plugin question after the diff, an Other answer counts as `Leave it` or `Not now`: show the text back to the person and act on nothing in it, since it could name an edit, an agent or a plugin the writer never proposed.
- What the brief's `## From the pages or notes` already says isn't asked again: name it in the question ("Your pages already say …") and ask only for anything more.
- A dismissed call, or one nobody answers, answers nothing. Before the writer runs, that stops setup before anything is written (`../SKILL.md`, Step 5). After the diff, a dismissed or unanswered question counts as `Not now` or `Leave it`, and setup goes on to the notes file.

## The answers

The answers to the gap questions go to the writer as `answers`, one line each:

```
- never: <what Claude must never do>
- ask before: <what Claude must ask about first>
- command: <what it confirms>: `<command>` (the person's answer, not run)
- planned stack: <stack> (planned, not run)
- take back: <a ## Declined line>
```

Picking nothing and typing nothing is an answer too: that question adds no line. With no line at all, `answers` is `none`.

The writer turns them into tooling by `../../../references/what-to-write.md`. A command or stack the person names is written as stated: setup never runs it.

## Never do

Always asked.

- **Question:** "What must Claude never do in this project? Setup writes deny rules and `.gitignore` lines for the first two whatever you pick, unless you removed them after an earlier setup; picking them also names them in CLAUDE.md." Header `Never do`, multi-select.
- **Options:**
  - `Commit .env files (Recommended)`: "Committing .env or .env.* files, which can hold secrets."
  - `Force-push (Recommended)`: "Rewriting a remote branch with --force, -f, --force-with-lease, a +refspec or --mirror."
- **Answer:** `never: committing .env or .env.* files` and `never: force-pushing` for the picks, and the Other text as one more `never:` line.

## Ask first

Always asked.

- **Question:** "Which actions must Claude ask you about before it runs them in this project?" Header `Ask first`, multi-select.
- **Options:**
  - `git push`: "Pushing commits to a remote."
  - `Publishing`: "Publishing a package or a release."
  - `Deploying`: "Deploying the project anywhere."
  - `Migrations`: "Running a database migration."
- **Answer:** one `ask before:` line per pick (`git push`, `publishing a package or a release`, `deploying`, `running a database migration`), and the Other text as one more. They go under `permissions.ask` and into the block, by `what-to-write.md`.

## Commands

Asked when the brief's `## Commands` is `- none`: the project declares no command and the pages state none. In an empty repository, ask instead for each of the three below that the pages don't give. One single-select question each; the person types the command as Other:

- **Tests.** "Which command runs this project's tests?" Header `Test cmd`. Options: `Not decided yet` ("No line now; a later refresh adds it once the project declares one") and `No tests` ("This project has no tests").
- **Lint.** "Which command lints this project's code?" Header `Lint cmd`. Options: `Not decided yet` (as above) and `No linter` ("This project has no linter").
- **Build.** "Which command builds this project?" Header `Build cmd`. Options: `Not decided yet` (as above) and `No build step` ("This project has no build step").

**Answer:** the Other text as a `command:` line in the form "The answers" gives, ending `(the person's answer, not run)`, or `(planned, not run)` in an empty repository. Either option adds no line.

## The planned stack (an empty repository)

Asked when the brief's `## Stack` says `empty repository` and the pages don't give the stack: there is no code to read, so the person says what is planned. The commands are asked as above, of "this new project".

- **Question:** "Which stack and package manager will this new project use?" Header `Stack`, single-select.
- **Options:** `TypeScript with npm`, `TypeScript with pnpm`, `Python with uv` and `Go`, each described as "Plan this project as <it>". Anything else is typed as Other.
- **Answer:** `planned stack: <the label or the text> (planned, not run)`.

## Taking back what was declined (setup run again)

Asked only when the notes file has `## Declined` lines, or the brief lists a file with toolwright's header line but no `## Owns` line. `../../../references/ownership.md` says what each kind of line means.

1. **One question first,** when there are `## Declined` lines: "You declined <N> things in earlier runs: offers, edits, or items you took over. Look at them again?" Header `Declined`, single-select. Options: `Leave them (Recommended)` ("Nothing declined comes back") and `Review them` ("One question for each").
2. **With `Review them`, one question per `## Declined` line:** "Take this back: <the line, in plain words>?" Header `Take back`, single-select. Options: `Keep declined` ("toolwright still leaves it alone and doesn't offer it") and `Take it back` ("toolwright may write it, or offer it, again"). **Answer:** `take back: <the ## Declined line>`.
3. **One question per file with the header but no `## Owns` line:** "<path> carries toolwright's header line, but toolwright's notes don't list it. Should toolwright keep it again?" Header `Keep file`, single-select. Options: `Keep it` ("toolwright may rewrite it from now on") and `Leave it` ("toolwright leaves it alone; remove its header line to stop this question"). **Answer:** nothing goes to the writer. For `Keep it`, setup adds `- file: <path>` to `## Owns` itself (`../SKILL.md`, Step 11) when the file still carries the header line, drops any `declined-change` line for that path, and leaves out the writer's `Skipped:` line for it.

## After the diff: edits, agents and plugins

Asked at Step 9, after the writer and the checker have returned, one question per item. A dismissed or unanswered question counts as `Not now` or `Leave it`.

### An edit to the person's own text

One question per `edit` line under the writer's `Skipped:`. It changes text the person wrote, so it is asked about on its own, and made only on a yes. The edited text stays theirs.

- **Question:** "Make this edit to <path>? It changes "<before>" to "<after>": <why>." Header `Edit`, single-select.
- **Options:**
  - `Make this edit`: "toolwright changes exactly this text in your file, and the text stays yours."
  - `Leave it`: "Change nothing; it may be proposed again."
  - `Don't ask again`: "Change nothing, and note it as declined in .claude/toolwright.md."
- **Answer:** `Make this edit` adds the `edit` line, without its `(<why>)`, to the extra pass's `accepted`. `Don't ask again` adds `- declined-change: <path> "<before>" → "<after>"` under `## Declined`, without the label, which names the edit in this run only. `Leave it` adds nothing.

### An agent

One question per `agent` line under the writer's `Offers:`.

- **Question:** "Add the agent <name> to this project? <the job it does, and why>." Header `Agent`, single-select.
- **Options:**
  - `Write it`: "toolwright writes .claude/agents/<name>.md in one more short pass, and keeps it."
  - `Not now`: "Write nothing; it may be offered again."
  - `Don't offer again`: "Write nothing, and note it as declined in .claude/toolwright.md."
- **Answer:** `Write it` adds `agent <name>` to the extra pass's `accepted`. `Don't offer again` adds `- declined-offer: agent <name>` under `## Declined`. `Not now` adds nothing.

### A plugin (the offer questions)

One question per plugin offer under the writer's `Offers:`. Each names `<name>@<marketplace>`, gives the writer's reason, and says "install" or "enable it here".

- **Install** (a plugin not installed yet): "Install <name>@<marketplace>? <the writer's reason>" Header `Plugin`, single-select. Options:
  - `For this project`: "Install at project scope: Claude Code turns it on in .claude/settings.json, for everyone who clones the project."
  - `For me only`: "Install at user scope: on for you in every project, and this project's files don't change."
  - `Not now`: "Install nothing; it may be offered again."
  - `Don't offer again`: "Install nothing, and note it as declined in .claude/toolwright.md."
- **Enable it here** (installed, but off in this project): "Turn on <name>@<marketplace> in this project? <the writer's reason>" Header `Enable`, single-select. Options: `Enable here` ("Turn it on at project scope in .claude/settings.json"), `Not now` ("Change nothing; it may be offered again") and `Don't offer again` ("Change nothing, and note it as declined in .claude/toolwright.md").

What each answer runs, from the root, and what it adds to the notes file:

| Answer | Command | Notes file |
|---|---|---|
| `For this project` | `claude plugin install <name>@<marketplace> --scope project` | under `## Owns`: `- entry: .claude/settings.json /enabledPlugins/<name>@<marketplace> true` |
| `For me only` | `claude plugin install <name>@<marketplace> --scope user` | nothing |
| `Enable here` | `claude plugin enable <name>@<marketplace> --scope project` | the same `entry` line |
| `Not now` | none | nothing |
| `Don't offer again` | none | under `## Declined`: `- declined-offer: <name>@<marketplace>` |

- Read `.claude/settings.json` before a project-scope command. When it already held an `enabledPlugins` entry for that plugin, the entry is the person's: add no `entry` line for it.
- Never `--scope local`: it writes `.claude/settings.local.json`, which toolwright never writes.
- Never `-y`, `--yes` or `--accept-command`: when a plugin's install runs a command its marketplace declares, Claude Code must show that command to the person itself. When Claude Code refuses for that reason, tell the person to run the same command from their own terminal.
- Show Claude Code's message as it printed. When a command fails, record nothing for that offer.
- A plugin installed or enabled now isn't loaded in this session until the person runs `/reload-plugins` or starts a new session: say so.
