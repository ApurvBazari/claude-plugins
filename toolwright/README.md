# toolwright

Sets up a project's Claude Code tooling, then keeps it current with today's Claude Code docs.

**Works in:** Claude Code ✓ · Cowork: untested · claude.ai chat ✗ (it needs a local project folder and git)

## Install

**From Anthropic's plugin directory** (once toolwright is listed): on claude.ai open **Customize → Plugins**, or run `/plugin directory` in Claude Code, and add **toolwright**.

**From this repository's marketplace:**

```bash
claude plugin marketplace add ApurvBazari/claude-plugins
```

```bash
claude plugin install toolwright@apurvbazari-plugins
```

Coming from onboard? See [Coming from onboard](#coming-from-onboard).

It needs `git`. It uses `jq` for the plugin catalogue query; without `jq` it makes no plugin offers. Nothing else to configure. The plugin holds only Markdown files, one manifest, a copy of the licence and its icon: no code, no hooks, no servers.

## What it does

- **Setup** reads your project (and your design pages, if you point to them), asks only what the project can't show, then writes the tooling: a block in `CLAUDE.md`, a block in `.gitignore`, rules, skills, agents, hooks and settings. MCP servers: offered as plugins from your catalogue; an `.mcp.json` entry only for a server you name (in an answer, or on your design pages). It writes what the project needs, not a fixed template.
- **Refresh** looks at what changed since `.claude/toolwright.md` was last committed. When nothing that matters changed, it stops after a few git commands and fetches nothing. Otherwise it updates only what the change calls for.
- **Check** reports whether what toolwright wrote is still in place, and writes nothing.
- It reads the official Claude Code docs at run time, and the writer may also search the web for current best practice. The official docs win on any fact about how Claude Code behaves; toolwright's own rules (the hook rules, the two boundaries, the offer rules) hold either way. It names any non-official source it used, with its URL, in the summary.
- It never commits, stages or pushes. Every change is a working-tree diff you can read, and git is the undo.
- Two boundaries are kept by configuration, not by a hook program: no committing `.env` files, and no force-pushing. Every setup writes the matching deny rules and `.gitignore` lines.
- It marks everything it owns, and leaves everything else alone. Text you wrote changes only when you say yes to that one edit, with you there. onboard's text and any other tool's marked block are never touched.

## Commands

| Command | What it does |
|---|---|
| `/toolwright:setup [pages=<folder>]` | Set up the project with you. `pages=<folder>` names a folder of design pages (relative to the project root, no spaces). Setup has no headless form. |
| `/toolwright:refresh [headless] [notes=<path>] [lessons=<file>]` | Bring the tooling up to date after changes. `headless` is for a calling workflow such as the orchestrator: it never asks, never installs and never commits. `notes=<path>` names the run's notes folder (relative to the project root, no spaces). `lessons=<file>` names a run's lessons file: refresh also writes the lessons you kept from it ([Lessons from a run](#lessons-from-a-run)). |
| `/toolwright:check` | Read-only report on what toolwright keeps: the notes file, each owned item, the version against the noted one, and problems in the created tooling. Fetches nothing. |

Arguments are a space-separated word list. A word toolwright doesn't know is ignored and named in the summary. Claude may start setup once you agree. It starts refresh only when you or a calling workflow ask to bring the tooling up to date, never on its own after an ordinary edit.

## What it reads, writes, and sends

| | |
|---|---|
| **Reads** | The project: manifests, CI files, command files, the README, tool config files, the folder layout, and a search of the source tree for a signal (never the whole tree). The docs pages you name with `pages=`, and the Markdown notes in the folder `notes=` names. With `lessons=`, the run's lessons file and, to judge its lines, the code, tests and docs they are about. Your `CLAUDE.md`, `.gitignore` and `.mcp.json`, untracked files in the write set, and the marker lines of your files. The full copy of a fetched page or another result that came back cut to a preview, which Claude Code saved in its own session folder, outside the project. Under the project's `.claude/` it opens only the paths it may write (`settings.json`, `rules/`, `skills/`, `agents/`, `hooks/`, `toolwright.md`) and nothing else there. It never opens a `.env` file or another secret. |
| **Writes** | This set, and only what each line names: its own marked block in the root `CLAUDE.md` or `AGENTS.md`; its own block in the root `.gitignore`; the entries it added to the root `.mcp.json` and to `.claude/settings.json`; files it created under `.claude/rules/`, `.claude/skills/`, `.claude/agents/` and `.claude/hooks/`; and `.claude/toolwright.md`. The one addition is an edit to text you wrote inside those paths, which it makes only after you say yes to that exact edit, with you there. Never `CLAUDE.local.md`, `.claude/settings.local.json`, a nested `CLAUDE.md` or `AGENTS.md`, `.github/`, `docs/`, or any other path. It never commits. A plugin install you accept is written by Claude Code itself: at project scope into `.claude/settings.json`, at user scope into your user settings, outside the project. |
| **Runs** | `git` (read-only commands: `rev-parse`, `remote -v`, `status`, `log`, `diff`, `ls-tree`; the first one asks where the repository's own git folder is, see [The summary](#the-summary)), `claude --version`, `claude plugin list --available --json` filtered with `jq`, `date` and `grep`, and, only for a run's lessons, `realpath` and, where there is no Glob or Grep tool, `ls`, `grep` and `find`. `claude plugin install` or `claude plugin enable` runs only after you accept a named offer. It runs none of your project's commands: no test, lint or build. |
| **Sends** | Requests for the official sources: `https://code.claude.com/docs/en/*.md` pages, the changelog and Anthropic's engineering blog (`https://www.anthropic.com/engineering`). The writer may also search the web, and open the pages its searches find, on any site; each non-official source it uses is named with its URL in the summary. Setup does all of this, and so does a refresh that found a change that counts (every such refresh, even on the same Claude Code version, even when it then changes nothing). A refresh also reads the changelog when Claude Code's version changed. A refresh where nothing changed fetches nothing, and `/toolwright:check` and the lessons skill fetch nothing. A plugin you accept is downloaded from its marketplace by Claude Code. toolwright itself sends no telemetry and no project files; the writer's web searches may name the project's stack. |
| **Installs** | A plugin or MCP server only when you accept a named offer. Offers come only from your own plugin catalogue, which holds every marketplace you have added (the query is in [references/catalogue.md](https://github.com/ApurvBazari/claude-plugins/blob/main/toolwright/references/catalogue.md)). Each offer names `<name>@<marketplace>`. The install is at project or user scope, never local. |

## Where it works

| Surface | Works? | Why |
|---|---|---|
| Claude Code (terminal, IDE, desktop Code tab) | ✓ | The full flow. |
| Cowork | Untested | Not verified. |
| claude.ai chat | ✗ | It needs a local project folder and git. |

## Details

### Coming from onboard

toolwright replaces onboard, which is removed from the `apurvbazari-plugins` marketplace and gets no more updates there.

**Update your copy of the marketplace first.** A third-party marketplace like this one doesn't update on its own unless you turned on auto-update, so until you run this, your copy still lists onboard and not toolwright:

```bash
claude plugin marketplace update apurvbazari-plugins
```

**What happens to onboard.** After that update, Claude Code switches onboard off at the next session start. Nothing is said in the session. `claude plugin list` may show `Removed from the "apurvbazari-plugins" marketplace` on onboard's entry, and `claude plugin update onboard@apurvbazari-plugins` may fail with "not found".

**Install toolwright yourself.** Claude Code doesn't do it for you:

```bash
claude plugin install toolwright@apurvbazari-plugins
```

If you installed onboard for one project, install toolwright for that project instead, from its folder:

```bash
claude plugin install toolwright@apurvbazari-plugins --scope project
```

onboard stays installed, switched off, until you remove it. That step is optional:

```bash
claude plugin uninstall onboard@apurvbazari-plugins
```

If `claude plugin list` still shows onboard for a project, add `--scope project` to that line and run it from the project's folder.

- **A project install changes that project's `.claude/settings.json`.** Claude Code's docs say it removes onboard's line from `enabledPlugins` there, and the `--scope project` install adds toolwright's. Both show in `git diff`: commit the file.
- **Managed settings.** If onboard is switched on in managed settings, Claude Code can't change them, so the notice comes back in `claude plugin list` until an admin removes `onboard@apurvbazari-plugins` there.
- **An onboard installed from Anthropic's plugin directory** is not reached by this marketplace's notice. Remove it where you installed it, and install toolwright as above.

**Which command now.** The `/onboard:*` commands went with the plugin.

| onboard | toolwright |
|---|---|
| `/onboard:start`, `/onboard:adopt` | `/toolwright:setup` |
| `/onboard:update`, `/onboard:evolve` | `/toolwright:refresh`, once `/toolwright:setup` has run in the project |
| `/onboard:check` | `/toolwright:check` |
| `/onboard:verify`, and onboard's research step | No counterpart |

**onboard's text stays as it is.** toolwright never edits onboard's text: the `<!-- onboard:…:start -->` sections, the files onboard created, and onboard's entries in JSON files. Setup adds toolwright's own block beside onboard's sections, so guidance may repeat until you remove onboard's. Setup reads the project itself, not onboard's state files.

**To remove onboard's text by hand:**

- In each `CLAUDE.md`, delete every section from an `<!-- onboard:…:start -->` line to its matching `<!-- onboard:…:end -->` line, both lines included.
- Delete the files onboard created, or keep one as your own by deleting its header line. They carry onboard's header near the top: `<!-- onboard v… | Generated: … -->` in Markdown, `# Generated by onboard` in a script.
- In a JSON file that carries `"_generated": {"by": "onboard", …}`, such as `.claude/settings.json` or `.mcp.json`, delete that `_generated` field and the entries onboard added. Keep your own entries, and toolwright's: `## Owns` in `.claude/toolwright.md` lists them.
- Delete onboard's state files: `.claude/onboard-meta.json`, `.claude/onboard-snapshot.json`, and the other `.claude/onboard-*` files (snapshots, drift log, research).

**Refresh waits for setup.** In a project onboard set up, `/toolwright:refresh` answers `toolwright: not set up` until `/toolwright:setup` has run there once.

### What a person is asked, and what is only offered

- Setup asks through the AskUserQuestion tool, one item per question, with a plain explanation of each. Questions come before anything is written, and again after the diff for each edit to your own text, each agent and each plugin it offers.
- An edit to text you wrote is made only on your explicit yes to that edit, with you there. A headless refresh never makes one: it lists it under `Skipped:`. onboard's text is never edited, even after a yes.
- Agents are offered one by one and written only when you accept each.
- Plugin offers: a plugin that is installed but off here is offered as "enable here"; one that is only available is offered as an install. Choose "Don't offer again" and it is remembered under `## Declined` in the notes file, so it isn't offered again; "Not now" changes nothing, and it may be offered again.
- A refresh you run with `lessons=<file>` asks about each lesson left waiting ([Lessons from a run](#lessons-from-a-run)).
- A headless refresh asks nothing and installs nothing. What needs a person goes in the summary as text under `Skipped:` or `Offers:`. A waiting lesson is only counted, under `Notes:`.

### The summary

Every run ends with a summary. Its first line is exactly one of:

- `toolwright: nothing to update`
- `toolwright: not set up`
- `toolwright: updated`
- `toolwright: stopped (<reason>)`, where the reason is one of `not a git repository`, `git not allowed`, `changelog not reached`, `writes refused`, `rules not readable`, `agent failed`, and, for setup, `setup has no headless form`, `no design pages at <folder>`, `setup needs the Agent tool` and `no answers`

The reply of the lessons skill has its own first lines (see [Lessons from a run](#lessons-from-a-run)).

Past refresh's early stops, and at the end of setup, come the headings `Changed:` (the changed files, with why), `Skipped:` (what it left alone, and the edits it did not make), `Offers:` (what only a person can choose) and `Notes:`, in that order, each heading alone on its line as plain text, no bold or other Markdown, each with `- none` when empty. `rules not readable` and `agent failed` mean an agent couldn't do its work: the run writes no notes file, and `Changed:` names each file an earlier pass wrote, uncommitted, for you or the caller to review or discard. That `stopped (…)` line takes precedence over `toolwright: updated`, even when a writer pass already wrote. A `stopped (…)` line for one of those or for `writes refused` comes once the agents have started, past refresh's early stops, so it still gives the headings. The first line `toolwright: nothing to update` from an early stop, `toolwright: not set up`, and a `stopped (…)` line for any other reason (refresh's early stops, Steps 1 to 4, and setup's own checks) carry no headings, only a `Notes:` line for something like an unknown argument word. A calling workflow can read the first line and the four headings. `/toolwright:check` prints its own report instead, headed `toolwright check`; outside a repository it says `toolwright: nothing to check (not a git repository)`.

With `lessons=`, two things differ:

- A refresh that has only a lesson you dropped to note, or only a new version line, starts no agent but still says `toolwright: updated` and prints all four headings.
- An early stop `toolwright: nothing to update` or `toolwright: stopped (changelog not reached)` can also give `Skipped:`, when a lesson belongs there, and a `Notes:` line that counts the rest, such as `Lessons: 2 in place, 1 waiting.`; it never gives `Changed:`.

`not a git repository` also covers a folder that is only laid out like one. A cloned project can contain such a folder, and its settings can make git run programs on `git status`, `git diff` or `git log`. So setup, refresh, check and the lessons skill first run `git rev-parse --absolute-git-dir --show-toplevel`. When the git folder it names is the current folder or one above it, or git fails or prints anything but two lines, they run no other git command, name the folder and write nothing. They also stop when the current folder is a folder named `.git` or inside one, even one whose name only adds a character you can't see, such as a carriage return, so a project kept inside a folder named `.git` stops too. So does a current folder whose path holds a line break, a tab or another character you can't see, whatever the folder is called. Linked worktrees, submodules and repositories with no commits are fine. If you run refresh headless, or the lessons skill, with an allow-list, allow `git rev-parse *`: a rule written for `git rev-parse --show-toplevel` alone ends the run with `toolwright: stopped (git not allowed)`.

### The notes file

`.claude/toolwright.md` is a short Markdown file with four sections: `## Claude Code version`, `## Last full check`, `## Owns` and `## Declined`. A lesson from a run that toolwright wrote has a line under `## Owns`, `- lesson: <path> "<text>"`, and `## Declined` notes one you dropped at refresh's question, took out, reworded or made your own. It holds no commit id: the commit the tooling was last matched to is the last commit that changed this file (`git log -1 --format=%H -- .claude/toolwright.md`). Commit it together with the tooling.

`## Last full check` is a UTC time. Every run that gets past refresh's early stops, and every setup, rewrites it, unless it stopped because an agent failed or couldn't read its rules: then it writes no notes file, so the window doesn't move past work that didn't happen. So once you commit the notes file, a change that needed no tooling stops counting, and later refreshes don't look at it again. A version-only refresh (Claude Code updated and nothing else changed) reads the changelog. When no entry concerns a kind of tooling, it rewrites only the version line, and the window moves only once that is committed. When an entry does, it goes past the early stops like any other refresh and rewrites `## Last full check` too. A refresh run again on its own output ends `toolwright: nothing to update` and changes only that one time line. A refresh that only notes a lesson you dropped runs no full check, so it leaves the time as it is.

### What it writes into your files

- In `CLAUDE.md` or `AGENTS.md`, between `<!-- toolwright:start -->` and `<!-- toolwright:end -->`. Each update replaces the whole block, so put your own text outside the markers. A lesson from a run is the one exception: reword it there and your words are kept, or take it out and it stays out ([Lessons from a run](#lessons-from-a-run)).
- In `.gitignore`, between `# toolwright:start` and `# toolwright:end`.
- A file it creates carries a header line saying toolwright keeps it: the first line, or the first after the closing `---` of its frontmatter or after a `#!` line. Remove that line and the file is yours: toolwright never writes it again, apart from an edit the person said yes to (setup or a refresh with a person; never headless).
- A half-broken block (one marker, or two blocks) is never guessed at. The file is left as it is and reported under `Skipped:`. A `settings.json` or `.mcp.json` that doesn't parse is never written.

### Lessons from a run

A calling workflow can finish a piece of work with a list of things that went wrong on the way. toolwright can turn such a list into lessons: one line each that keeps a later session from making the same mistake. A lesson goes into your tooling only when you say yes to it, and then word for word.

**Who starts it.** The calling workflow, such as the orchestrator. It writes what went wrong into a Markdown file for the run, and passes it as `lessons=<file>`, a path from the project root with no spaces. You never start `toolwright:lessons` yourself: it isn't in the `/` menu.

1. The workflow starts the skill `toolwright:lessons` with `notes=<folder> lessons=<file>`. A fresh read-only helper judges each new line. A line becomes a lesson only when the mistake would probably happen again and nothing would warn of it: not the code, a test, a check, the tooling or the docs. The other lines are listed with why they were left out. The skill asks nothing and writes nothing.
2. The workflow puts the lessons in its file, and you decide which to keep.
3. `/toolwright:refresh` with the same `lessons=` writes the kept ones. A lesson about one part of the code goes into a rule file under `.claude/rules/`, and one about the whole project into toolwright's block in `CLAUDE.md` or `AGENTS.md`, under the heading `## Lessons from earlier runs`. When a lesson can't go in its place, it goes in no other, and `Skipped:` says why: the file is yours, say, or a rule file has uncommitted changes.

**The question about a waiting lesson.** A lesson you haven't decided on can be left waiting. To answer, run `/toolwright:refresh lessons=<file>` with the run's file: without `lessons=`, refresh doesn't ask. It asks about each waiting lesson before it starts any agent. It shows the whole lesson, where it would go and what it came from, with three answers: `Keep it`, `Drop it` (don't ask about this one again) and `Not now` (it is asked again the next time you run refresh with that file). You can also type your own words, and those are written instead. Put a name that starts with `@` in backticks: Claude Code can read a bare one as a file to load, so refresh asks again. Only the words can change there, not the file. A headless refresh never asks: it says under `Notes:` how many wait. Your answers are kept in toolwright's notes file, so the run's own file goes on saying `waiting`.

**Taking one out, rewording it, or getting one back.** To change a lesson, edit the line where it stands. Your edit counts from the next session on, and toolwright's notes catch up at the next refresh that has work to do.

- Reword it and your words are kept, on one line.
- Take it out and it stays out: toolwright never puts it back by itself. The same mistake happening again can bring a new suggestion, in other words, for you to decide on.
- To get back one you dropped at refresh's question or took out, run `/toolwright:setup` again: it asks whether to take back what `## Declined` lists. A lesson comes back only while its file is there and still toolwright's. When setup can't bring it back, write the line yourself, outside toolwright's markers or in a rule file of your own. One you drop at the workflow's own question isn't noted, so it can be suggested again when the same thing goes wrong.
- Take over the whole block or rule file and its lessons are yours too.
- A lesson about code that is gone stays where it is. Refresh names it under `Skipped:` each time it writes tooling, for you to take out.

`/toolwright:check` gives each lesson toolwright keeps a state: `in place`, `taken out or reworded`, `handed over` or `gone`. It also says when the code a lesson is about is gone.

**The skill's reply.** Its first line is exactly one of:

- `toolwright: lessons (<n>)`
- `toolwright: no lessons`: nothing was new, or every new line was left out (the reply then still lists them under `## Left out`)
- `toolwright: not set up`
- `toolwright: stopped (<reason>)`, where the reason is one of `not a git repository`, `git not allowed`, `no lessons file named`, `no lessons file at <path>`, `rules not readable`, `agent failed` and `realpath not available`

`toolwright: stopped (realpath not available)` means Claude Code refused the `realpath` command, or it isn't installed. If you run unattended with an allow-list, allow `realpath *` as well. When refresh can't take the lessons file up (it isn't a `.md` file inside the project and outside `.claude/`, or `realpath` never ran), it doesn't stop: it does its ordinary work and says so under `Notes:`. So `toolwright: nothing to update` alone doesn't mean the lessons were handled. The exact rules, the form of the lessons file among them, are in [references/run-lessons.md](https://github.com/ApurvBazari/claude-plugins/blob/main/toolwright/references/run-lessons.md).

### Where it is less airtight

- **If you edit the notes file by hand** in a later commit, the last commit that changed it moves, and refresh's window moves past changes it never saw. Let toolwright write the notes file.
- **Merging: two parallel branches** that both ran a full refresh can clash on the one `## Last full check` line when merged. Take either side and run refresh again, as for any tooling clash.
- **The `.env` and force-push configuration is deny rules, not a security boundary.** It does not cover a `.env` that is already tracked by git, nor `git -C <dir> …`, `git -c …`, an absolute path to git, `sh -c '…'`, or combined short flags such as `-uf`. The read rules stop Claude's file tools and the read commands Claude Code recognises, not a script that opens the file. Setup says this when it finishes.
- **Package folders.** The deny rules sit in the root `.claude/settings.json` only, and a session started inside a package folder applies that folder's own settings alone, so it needs the same rules there. toolwright writes only the root's, and says so.
- **An unattended run without a permission mode that allows it can't write under `.claude/` or the root `.mcp.json`**, because they are protected paths. In `default` or `acceptEdits` mode with nobody there, a refresh updates only the root `CLAUDE.md` or `AGENTS.md` block and the `.gitignore` block, and lists what was refused. The notes file `.claude/toolwright.md` is refused too, so the window never moves and every later refresh repeats the full check. `dontAsk` denies these writes as well. `bypassPermissions` allows them, and `auto` sends them to a classifier, which allowed them when tested. This matters to an orchestrator that calls refresh headless: set the permission mode it runs in on purpose.
- **Hooks it writes take effect at once** in the session that is running, not only the next one. Setup names each hook it adds.
- **A shallow clone, or a notes file never committed,** gives refresh no window to compare. It reads the whole project and says so in the summary.
- **What counts as a lesson is judgement.** The helper can leave out one you wanted, or suggest one you don't. You see every line it left out. toolwright takes `keep` in the run's file as your yes, so the calling workflow has to ask you.
- **A lesson can go stale.** When the code it is about is gone, toolwright names it and never removes it. Each lesson costs every later session a line, so take out the ones you no longer need.
- **Refresh has to know a notes file exists.** In a project that onboard set up, refresh answers `toolwright: not set up` until setup has run there once. Setup adds toolwright's block beside onboard's sections, so guidance may repeat until you remove onboard's.

### Reading the plugin

The rules live in Markdown pages under the plugin's `references/` folder, each stated once: the write set and markers ([ownership.md](https://github.com/ApurvBazari/claude-plugins/blob/main/toolwright/references/ownership.md)), what to write kind by kind ([what-to-write.md](https://github.com/ApurvBazari/claude-plugins/blob/main/toolwright/references/what-to-write.md)), what testing taught ([lessons.md](https://github.com/ApurvBazari/claude-plugins/blob/main/toolwright/references/lessons.md)), the rules for a lesson from a run ([run-lessons.md](https://github.com/ApurvBazari/claude-plugins/blob/main/toolwright/references/run-lessons.md)), the catalogue query ([catalogue.md](https://github.com/ApurvBazari/claude-plugins/blob/main/toolwright/references/catalogue.md)) and how free text is fenced as data before it reaches the writer ([untrusted-input.md](https://github.com/ApurvBazari/claude-plugins/blob/main/toolwright/references/untrusted-input.md)). The internal conventions are in [CONVENTIONS.md](https://github.com/ApurvBazari/claude-plugins/blob/main/toolwright/CONVENTIONS.md). Claude Code's own docs are at https://code.claude.com/docs/en/.

## License

MIT. See [LICENSE](https://github.com/ApurvBazari/claude-plugins/blob/main/toolwright/LICENSE).
