# Changelog

## 2.0.2 — 2026-12-15

### Changed
- **Pickup numbers its four choices, and you can answer with the number.** Type `1` for Execute, `2` for Edit, `3` for Discard or `4` for Keep for later, or name the choice as before. A number and a name that disagree, such as "2 discard", change nothing, and Claude asks again. So does a first letter alone, because Execute and Edit both start with E. After other work the choices have expired, so a later `1` is about that work, just as "execute" is.
- **Pickup still asks in a message, not with a picker.** We tried a picker again on Claude Code 2.1.347. In 14 of 14 sessions on Opus and Sonnet, Claude didn't write out the notes above the picker, even when the skill told it to. You saw only a short summary, so you could have chosen without having read the notes.

## 2.0.1 — 2026-12-14

Nothing changes in how handoff works. This version exists so that Anthropic's plugin directory can take 2.0.0's changes.

### Changed
- **`plugin.json` has no `displayName` and no author URL again, as in 1.0.3.** The directory still serves 1.0.3, and it refuses an update whose `name`, `displayName` or `author` differ from that version's. It refused 2.0.0 for that reason. Claude Code now shows the plugin as `handoff`, not `Handoff`.

## 2.0.0 — 2026-12-12

**handoff no longer reminds you at session start.** To continue saved work, run `/handoff:pickup` or say "continue where we left off". The reminder came from a session-start hook. Anthropic's plugin directory now takes hooks and scripts only from organizations with Verified status, and this plugin's organization doesn't have it, so this version has no hook and no scripts. A handoff you saved with any 1.x version still works.

### Changed
- **Execute moves the handoff to the archive before the work starts, not after it.** This way no other session picks up the same notes. Claude tells you where the file is now. If the session is cut off, move that file back to `.claude/handoff/active.md`, and pickup offers it again. Check first that no newer handoff is saved there.
- **Pickup shows the notes and the four choices in one message, and you answer by naming a choice.** 1.x asked with a picker. Current versions of Claude Code can cut the text in front of a picker to a summary, so you could be asked without having seen the notes. An answer that names no choice, such as "ok", changes nothing.
- **"Save for later" is now "Keep for later", and it changes nothing.** It used to keep the reminder quiet for a day. There is no reminder any more, so there is nothing to keep quiet.
- **A handoff is never archived because of its age.** From 90 days on, pickup says how old it is and no longer recommends Execute. What happens to it is up to you.
- **Pickup always says that someone else may have written the notes.** 1.1.0 and 1.1.1 said it only when the file was committed to git, 1.1.2 also when it couldn't tell, and 1.0.3 not at all.
- **Save asks about `.gitignore` once, before it creates `.claude/handoff/`.** You can add the line or skip it. If there is no `.gitignore`, adding the line creates one. In a project that already has that folder, save doesn't ask, so check there yourself that `.gitignore` covers it.
- **Save uses the folder the session was started in, or the worktree it moved to, and says which one.** In 1.x it used the folder that the shell was in. After a command in a subfolder, the handoff could land there, and the next session didn't find it. Pickup, check and discard now look in the same folder as save.
- **Append puts the new notes first.** In 1.x they went below the old ones.
- **Save ends by saying how to continue.** Its last line names `/handoff:pickup` and the phrase, where 1.x said that the handoff would come back by itself.
- **Pickup and check say so when `.claude` or `.claude/handoff` can't be opened,** for example after a change of permissions, instead of reporting that nothing is saved.
- **Pickup and check also count the saved commits that the project no longer has,** for example after a reset to an older commit. The number of commits since the save alone reads 0 then, as if nothing had moved.
- **`/handoff:check` reports less, and writes nothing.** The lines about the reminder, the settings and whether the file is committed to git are gone. It now tells you when part of the handoff's path is a link.
- **Three files in `.claude/handoff/` have no use any more:** `settings.md`, and `snooze-until` and `progress.txt`, which only 1.1.0 and later wrote. handoff ignores them and leaves them alone. You can delete them.

### Removed
- **The session-start hook and all the scripts.** The skills now hold the few shell commands they need, so you can read all of them there.
- **The settings file, the limit on archived files, and the question about that limit.** Nothing in the archive is deleted any more. 1.x kept the newest 10 files by default.
- **The progress tags.** In 1.x, handoff tagged a handoff `progress-made` from 3 commits after the save, or the number you set, and `branch-changed` when the branch had changed. Pickup still shows the number of commits since the save and whether the branch changed, and check shows the saved branch beside the current one.

### Security
If you come from 1.0.3, all of these are new to you. 1.1.2 had some of them, in full or in part. Where it did, the point says so.

- **handoff reads saved notes only when you start one of its skills,** with a command or in your own words. The hook in 1.0.3 put the full text of the notes into Claude's context at session start. The hook in 1.1.2 no longer did that, but it told Claude to run pickup, which read them before you had asked. A handoff file can arrive with a cloned project, so someone else's text could reach Claude that way.
- **The saved commit is passed to git only when it looks like a commit id.** In 1.0.3, a handoff file could hold a git option in that place and make git create a file. 1.1.2 had this fix.
- **handoff runs git only in the project's own repository.** A cloned project can hold a subfolder that is made up to look like a repository and names a program for git to run. In 1.0.3, starting a session in such a subfolder could start that program, if the subfolder also held a handoff. 1.1.2 fixed that, but its save still ran git in the current folder.
- **Pickup and check show the notes in a block that the notes can't close early.** They show a saved date or commit only when it looks like one, and a branch or folder only when it is one line without backticks or vertical bars. In 1.1.2 only pickup did this, and it took any one line without backticks as the date.
- **Links are checked first.** No skill opens an `active.md` that is a link. If a folder on the way to it is a link, save, pickup and discard name the place it leads to, and stop when they can't. Save never changes a `.gitignore` that is a link. Execute and Discard never move the handoff into an archive folder that is a link: a cloned project could point it at a folder that Claude Code loads, such as `~/.claude/agents`. 1.1.2 followed links, except for its scratch file and for a handoff that had expired.
- **handoff looks for changes from another session before it changes the file.** Save, pickup and discard read the handoff again right before they replace, edit or archive it. If it changed in the meantime, you are told and asked again.

## 1.1.2 — 2026-12-12

### Changed
- **`/handoff:check` and `/handoff:pickup` read the progress signals from a scratch file.** `compute-progress.sh` now writes its `key=value` lines to `.claude/handoff/progress.txt`, and both skills show that file with `cat` and remove it in the same command. Before, the skills ran the script's printed output back through the shell as code, which Anthropic's plugin directory reads as a download-and-run command. The values are now written as they are and only ever shown, so a quote, `$` or backtick in a branch or folder name stays plain text. If the file can't be written, the script prints the same lines itself and says why, so pickup still asks before it resumes in another folder, and check still reports a snooze. `/handoff:check` used to say it writes nothing; it now says it changes nothing, because the one file it writes is gone when the step ends.
- **`/handoff:check` and `/handoff:pickup` never write their progress file through a symlinked state folder.** If the project's `.claude` or `.claude/handoff` is a symlink to a folder elsewhere (a cloned repository can ship one), `compute-progress.sh` writes nothing there, prints its values itself and says why, and the skills show and remove the scratch file only after the script succeeds, so their progress step never writes or deletes a file outside the project. Pickup doesn't archive an expired handoff there on its own either: it says the handoff has expired and that its folder is a link, and asks as usual.
- **`CONVENTIONS.md` and the save skill's prompt files cite skills by their real paths** (`skills/save/SKILL.md` and so on), so every reference resolves.
- **The listing icon and its SVG source moved into the plugin's manifest folder, where Anthropic's plugin directory asks for them.** The manifest's `icon` field points at the new place. The plugin never reads the icon, so nothing it does changed.

### Fixed
- **Pickup warns about a committed handoff behind a link too.** When a repository commits `.claude` as a link to one of its own folders, git doesn't match the handoff file through the link, so pickup left out its "someone other than you may have written it" line. `compute-progress.sh` now checks whether the file it reads is one of the files the repository tracks, wherever the link leads. When it can't tell (a link to somewhere else, or a `.claude` folder that is a submodule or another repository), `/handoff:check` shows `unknown` instead of `no`, and pickup says it couldn't tell. Outside a git repository, `/handoff:check` now shows `no`.
- **The progress step no longer trusts a git repository planted in a project subfolder.** A cloned project can contain a subfolder that is itself laid out as a git repository. When you worked in that subfolder, 1.1.1 could run a program that the planted repository named, or never finish. `compute-progress.sh` now finds your project's own repository first and runs git only there.
- **A saved branch or folder that ends in a quote no longer reads as changed.** The frontmatter reader stripped a leading and a trailing quote separately, so `saved-at-branch: fix-"q"` read back as `fix-"q`, and pickup reported a branch change (a folder ending in `"x"` likewise read as a cwd mismatch). It now strips only a matching pair, `"…"` or `'…'`.
- **`/handoff:check` now shows its values.** Its progress step set them in a shell that printed nothing, so the report had no numbers to read.

## 1.1.1 — 2026-12-11

### Changed
- **The docs name the working directory in words.** `CONVENTIONS.md` wrote the working-directory variable the way a shell reads it, and Anthropic's plugin directory refused 1.1.0 for that line, reading it as handoff taking a value from your machine to send elsewhere. That line and one older changelog line now say it in words.
- **The snooze test behind `/handoff:check` and `/handoff:pickup` reads all of `find`'s output.** `compute-progress.sh` piped `find` into `grep -q`, which ShellCheck 0.12 flags: under `pipefail`, `grep -q` can stop reading early and make the pipeline look failed. It now lets `grep` read everything, which can't change the answer, since `find` lists at most one file here. Nothing you see changes.

## 1.1.0 — 2026-10-31

### Changed
- **The SessionStart hook only announces a saved handoff; it no longer prints the file.** It checks that `.claude/handoff/active.md` exists and is not snoozed, then emits one fixed notice that routes to `/handoff:pickup`. The notes, frontmatter and progress signals never reach Claude's context from the hook. Before, the hook printed the directive inside `<untrusted-source>` tags and the frontmatter values in a "trusted" block, unescaped — so a handoff committed to a cloned repository could close the tag or plant text in the trusted block. The new hook has no shell variables, no command substitution and calls no other file, which is what Anthropic's plugin directory requires of hook scripts in a plugin that lives in a subfolder of its repository.
- **`/handoff:pickup` now does what the hook used to do.** It reads the file, computes progress (commits since the save, branch change, age), archives a handoff older than `stale-day-threshold` as `expired`, shows the notes as data, and warns when the handoff file is committed to git (someone else may have written it). The four-option flow is unchanged.
- **Snooze is a marker file.** "Save for later" (new `scripts/snooze.sh`) still writes `deferred-at`, and now sets `.claude/handoff/snooze-until`'s modification time to the end of the window (`deferral-snooze-hours`, default 24, capped at one year). The hook stays quiet while that time is in the future. A `deferred-at` without the marker no longer snoozes: a handoff you snoozed with 1.0.x is offered once more at the next session start.
- **One archive path.** New `scripts/archive-active.sh` moves the active handoff to `archive/<consumed|discarded|expired>-<ts>.md`, clears the snooze marker and applies `archive-retention`. Pickup and `/handoff:discard` both use it.
- **`/handoff:save` says what it writes** in its description (`.claude/handoff/active.md`, and `.gitignore` when you accept), clears an old snooze marker so a new handoff is offered at the next session start, and now offers to create `.gitignore` when the project is a git repository without one.
- **`/handoff:check`** reads the snooze from the marker with the same test as the hook, and reports whether the handoff file is committed to git.
- Hook command quotes the whole path: `bash "${CLAUDE_PLUGIN_ROOT}/hooks/session-start.sh"`.
- Manifest adds `homepage`, `documentationUrl`, `supportUrl`, `privacyPolicyUrl` and `author.url`; the plugin folder now ships its own `LICENSE`. The README now starts with what the plugin reads, writes and sends, and where it works.
- The plugin description is shorter (under 120 characters), as the repo's manifest rule requires.

### Removed
- `hf_get_body` from `scripts/handoff-lib.sh` (nothing extracts the body in shell any more).

### Added
- **Listing icon and display name.** A 512 px PNG icon for Anthropic's plugin directory, drawn from what handoff does (its SVG source sits beside it in the assets folder), and the display name "Handoff".

### Fixed
- **A saved-at-sha that looks like a git option no longer reaches git.** `compute-progress.sh` passed the value straight to `git rev-list`, so a handoff file committed to a repo with `saved-at-sha: --output=<path>` made `/handoff:pickup` create a file named `<path>..HEAD`. The value must now be 7–40 hex characters; anything else counts as unknown. A belt case reproduces the attack.
- **Saved notes can't escape their block in pickup.** The body was shown in a plain triple-backtick fence that the body itself could close. Pickup now opens the block with one more backtick than the longest run in the body, shows metadata only when it has the expected shape, and treats the notes as untrusted data.

## 1.0.3 — 2026-09-15

### Changed
- **Plugin-root `CLAUDE.md` renamed to `CONVENTIONS.md`.** Claude Code never loads a `CLAUDE.md` at a plugin root as project context, so the file was inert weight in the shipped payload and `claude plugin validate --strict` flagged it on every plugin. The content is unchanged — it is the internal conventions doc for developing this plugin — it just no longer claims a filename the runtime reserves for project context. `handoff` now passes `claude plugin validate --strict` clean.

## 1.0.2 — 2026-07-03

### Fixed
- Hook timeout was `3000` (read as 50 minutes; the unit is seconds) — now `10s` so a hung hook can't block session start. (H1)
- `compute-progress.sh` mis-read frontmatter when the directive body contained a `---` horizontal rule (naive toggle parser); it now shares one correct reader with the hook and prune. (H2, H7)
- `merge-fm-key.sh` silently no-op'd on a file with no frontmatter (a "Save for later" snooze could be lost with no error); it now exits non-zero with a message. (H3)
- pickup **Edit** no longer tries to spawn the user's editor (which hangs a non-interactive session) — it revises the directive conversationally, mirroring save. (H4)
- `archive-retention: null` (and `-1`) now normalize to `unlimited` consistently across the check display and the prune behavior (they previously disagreed — check showed `10`, prune kept everything). (H6)
- Hook: a future `deferred-at` no longer suppresses the handoff forever; the stale auto-archive note is only emitted when the archive move actually succeeds. (H9)

### Changed
- Frontmatter reading, body extraction, ISO parsing, and retention normalization consolidated into one shared `handoff/scripts/handoff-lib.sh`, sourced by the hook, `compute-progress.sh`, and `prune-archive.sh` (removes three divergent parser copies). (H7)

### Removed
- The `trigger-phrases` setting from the docs — it was never read by any code. The save skill auto-invokes via its skill `description`, not a configurable phrase list. (H5)

### Tests
- New: shared-lib unit tests, cross-script frontmatter agreement, retention agreement (check vs prune), hook snooze paths (incl. future-deferred), settings-override coverage; hooks.json timeout ceiling assertion.

## 1.0.1 — 2026-06-11
- fix: quote ${CLAUDE_PLUGIN_ROOT} in the SessionStart hook command (OR-01 exit-127 guard).
- fix: SK-04 save/pickup/discard descriptions; set -euo pipefail on merge-fm-key.sh; widen compute-progress.sh BSD-date fallback.

## 1.0.0
- Stability milestone — handoff is promoted to 1.0.0. The public surface (the four skills `save` / `pickup` / `check` / `discard`, the SessionStart resume hook, and the `.claude/handoff/` folder layout) is now considered stable; breaking changes from here bump the major version. No functional changes since 0.2.0.

## 0.2.0
- Folder-layout migration: handoffs now live under `.claude/handoff/` (an `active.md` plus an archive) instead of a single flat file. Adds a staleness threshold that auto-archives old handoffs and a retention cap. (#56)
- Progressive-disclosure refactor: SKILL.md set slimmed with detail pushed into references; the resume path routes through `/handoff:pickup` with the four-option flow (Execute / Edit / Discard / Save-for-later), and `/handoff:check` provides a read-only inspector. (#56)
- SessionStart hook surfaces a saved handoff at the next session start; directive content is wrapped in untrusted-source framing so routing/metadata is trusted but the directive itself is treated as data.

## 0.1.0
- Initial release. `/handoff:save` captures session intent (auto-invoked on end-of-session phrases, confirmed via `AskUserQuestion` before writing); a SessionStart hook surfaces the saved handoff in the next session. User- and intent-invokable.
