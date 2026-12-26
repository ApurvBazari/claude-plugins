# Privacy

This policy covers the five plugins in this repository: `toolwright`, `notify`, `handoff`, `walkthrough` and `lens`.

## The short version

- The plugins have no server and no account. They collect no analytics or telemetry.
- Nothing is sent to the author, ever.
- Everything a plugin writes stays on your machine, in your project or your Claude settings folder.
- The plugins run inside Claude. What Claude reads while using them is handled under the terms of your Claude plan, as in any other session.

## What each plugin touches

| Plugin | Reads | Writes | Network |
|---|---|---|---|
| `toolwright` | Your project's manifests, CI, command and tool config files, README and folder layout, a search of the source tree (never the whole tree), the design pages and notes folder you name, a run's lessons file when one is named, with the code, tests and docs its lines are about, and your `CLAUDE.md`, `.gitignore`, `.mcp.json` and the `.claude/` paths it may write. Never a `.env` file or another secret. | Its own marked blocks in the root `CLAUDE.md` (or `AGENTS.md`) and `.gitignore`, its entries in `.mcp.json` and `.claude/settings.json`, the files it creates under `.claude/rules/`, `.claude/skills/`, `.claude/agents/` and `.claude/hooks/`, and `.claude/toolwright.md`. Text you wrote changes only after you say yes to that edit. It never commits. A plugin install you accept is written by Claude Code to your project or user settings. | Setup, and a refresh that finds a change that counts, read the public Claude Code docs, its changelog and Anthropic's engineering blog, and may search the web. Those searches may name your project's stack, and the summary names any other source used. A refresh also reads the changelog when Claude Code's version changed. A refresh where nothing changed fetches nothing, and `/toolwright:check` and `toolwright:lessons` fetch nothing. A plugin you accept is downloaded from its marketplace by Claude Code. |
| `notify` | Claude Code's hook events | A copy of its script, a config file and three hook entries in the Claude settings scope you choose | None. Notifications go to your operating system's notification centre and can show Claude's last message, which you can turn off. |
| `handoff` | The current session, when you save. `.claude/handoff/` and `.gitignore` in your project, and its current branch and commits | `.claude/handoff/` in your project; optionally one `.gitignore` line | None. In a partial clone, an older git may itself contact your project's own remote. handoff's README says when. |
| `walkthrough` | The current session, and the files or subject you name | One HTML file, by default in `.claude/walkthrough/` | None. The pages it makes load nothing from the network. |
| `lens` | The session's diff, its spec and plan, and the source it cites | `.claude/lens/` in your project; optionally one `.gitignore` line | None |

Each plugin's README has the full list under **What it reads, writes, and sends**.

## Your data and its removal

The plugins store nothing outside the paths above. To remove what a plugin wrote, delete those paths. `/notify:uninstall` removes notify's hooks and files for you.

onboard was removed from this marketplace, and toolwright replaces it: `claude plugin install toolwright@apurvbazari-plugins`. Removing onboard leaves what it wrote in your projects. [toolwright's README](https://github.com/ApurvBazari/claude-plugins/blob/main/toolwright/README.md#coming-from-onboard) lists those files and how to delete them.

## Contact

Questions or concerns: open an issue at [github.com/ApurvBazari/claude-plugins/issues](https://github.com/ApurvBazari/claude-plugins/issues).

_Last updated: 2026-12-26._
