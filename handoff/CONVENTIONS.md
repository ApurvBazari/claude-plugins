# handoff: internal conventions

How this plugin is built, and why. For what it does, read `README.md`.

## Design choices

| Topic | Choice | Reason |
|---|---|---|
| **What ships** | Markdown, one manifest, the icon (PNG and its SVG source) and `LICENSE`. No scripts and no hooks | Anthropic's plugin directory takes scripts and hooks only from organizations with Verified status. This one doesn't have it |
| **Storage** | `.claude/handoff/active.md`, one at a time, with an `archive/` folder beside it | One place to look. `.gitignore` can cover it with one line |
| **Saving** | A wrap-up phrase starts save, and save asks before it writes | A false start costs one click |
| **Resuming** | The user asks. Pickup shows the notes and four numbered choices (Execute, Edit, Discard, Keep for later) in one message, and the user answers with a choice's number or its name | Nothing happens that the user didn't pick |
| **Who starts what** | Claude can start save, pickup and check from what the user says. Only the user can start discard | The phrases are in each skill's `description`. There is no list in code and no setting for them |
| **Content** | What to do next, in prose. No commits, branches or file lists | The next session can look those up, and they would be out of date |
| **Trust** | The notes are data until the user picks Execute | A handoff can arrive with a cloned project |

There is no reminder of any kind, by the owner's decision. Don't add one: no hook, no rule file, no change to the user's settings or `CLAUDE.md`. Save's last line tells the user how to continue, and that is all.

## The shell blocks

The skills hold four shell blocks. The first line of each is a comment with its name.

| Block | In | What it prints |
|---|---|---|
| `handoff:facts` | save | Links, the four `saved-…` lines for the top of the file, and whether to ask about `.gitignore` |
| `handoff:signals` | pickup and check, identical | Links, each folder on the way that can't be opened (`unreadable=`), the age in days, whether the folder is the same, the branch, the commits since and the commits of the save that the project no longer has, and the number of archived files |
| `handoff:archive` | pickup and discard, identical except the `k=` line | `archived=<path>` or `not_archived=<reason>` |
| `handoff:links` | discard | Links, then `links_checked=yes` |

`facts`, `signals` and `links` only read. `archive` is the only block that changes anything: it creates the archive folder and moves one file. Its `k=` line is `k=consumed` in pickup and `k=discarded` in discard. For Discard in pickup, Claude runs pickup's block with `k=discarded`. The block takes only those two values, so a wrong value moves nothing and says why. A missed edit can't be caught there, because the block then reads as Execute's: the file is archived under a `consumed-` name, and Discard tells the user that the name is wrong.

The copies are there on purpose. A block in a shared file would cost another read, and that read could be skipped.

### Rules for every block, and why

- **It works in bash and in zsh.** Claude Code may run it in either.
- **It prints a line that shows it ran.** `signals` always ends with `archived_files=`, `links` with `links_checked=yes`, and `archive` prints `archived=` or `not_archived=`. Without that line, pickup, check and discard say that the block did not run and stop. An `archive` that printed neither has moved nothing: Execute then does none of the work, and Discard says that the handoff is still there. Otherwise a block that never ran would look like one that found no links. `facts` needs no such line: save can't go on without the four values it prints.
- **It prints plain lines, and nothing it prints is ever run.** The lines hold names from the user's disk and text from the handoff. A value that can't be worked out is empty or missing, the skills show `unknown`, and the flow goes on. `facts` is the exception: it prints the word `unknown` itself for the commit and the branch, because save copies its lines into the file as they are.
- **It starts with `export LC_ALL=C`** (`facts`, `signals` and `links`). In a UTF-8 locale, `sed` and `tr` on macOS stop with an error at a byte that isn't valid UTF-8, and a handoff or a link can hold one. In the C locale every byte is accepted, and a name in UTF-8 stays whole.
- **git runs only in the project's own repository.** The block looks for the nearest folder, from the current folder up, that has a `.git` entry, and runs `git -C` there. Left to search for itself, git can settle on a subfolder that is laid out as a repository, and obey its config, which can name programs to run. Such a subfolder can arrive with a clone. A `.git` entry can't, because git never checks out that name.
- **git runs with `GIT_NO_LAZY_FETCH=1`.** In a partial clone, git fetches a commit it doesn't have. That contacts the remote, and can start a program that the config names. The saved commit comes from the handoff, so it can be one that is missing. git obeys the variable from 2.45.0, and from the maintenance releases 2.39.4, 2.40.2, 2.41.1, 2.42.2, 2.43.4 and 2.44.1.
- **Only three git commands are used:** `rev-parse --short=7 HEAD`, `branch --show-current` and `rev-list --left-right --count`. The last one counts both ways from the saved commit: commits made since, and commits of the save that the project no longer has. A plain `rev-list --count` reads 0 for a project that was moved back. The `=7` keeps the saved commit at 7 characters or more: a plain `--short` follows the repository's `core.abbrev`, which can be as short as 4, and pickup and check accept only 7 to 40. Never `status`, `ls-files`, `diff` or `check-ignore`. git starts a file-watching program that the config names for a command that reads the index, such as `status` or `ls-files`, and the monitor case in `test_planted_repos.sh` shows it for `ls-files`.
- **The saved commit reaches git only when it is 7 to 40 hex characters.** The block checks this itself. A value such as `--output=<path>` would otherwise make git write a file.
- **Links are printed with `readlink -f`, and only when it succeeds.** It gives the final place. Without `-f`, a link to a link would show only the next link and hide where a change would land. When part of the target is missing, `readlink -f` on macOS fails but still prints a path, and that path can be cut short. So the block prints nothing after the `->` then, and a linked folder stops the flow. macOS before 12.3 has no `-f`, so there a linked folder always stops the flow. A path that holds a control character isn't printed either: a link's target can hold line breaks that would forge a line of output, and removing them would show the user another path. Last, `dest()` checks with `-ef` that the path is the very place the link leads to. That catches a line break at the end, which `$(…)` drops and macOS's `readlink` doesn't show, and a target whose last part alone is missing, which GNU's `readlink -f` accepts.
- **A file is moved, never deleted and never overwritten.** So a wrong choice or a cut-off session can be undone. If the name is taken, `archive` adds a number. Nothing limits the number of archived files.
- **`archive` never moves a file into a linked archive folder.** It checks before `mkdir -p`, which accepts a link to an existing folder, so the move would land there. A cloned project can point that link at a folder that Claude Code loads, such as `~/.claude/agents`, and the notes file would then be loaded in every session. A linked `.claude` or `.claude/handoff` is allowed, because the user is told where it leads first, and the file then moves only inside the folder it already lives in.

## Rules the skills follow outside the blocks

- **What the user must see is in the last message of a turn, or inside a question.** Claude Code can cut the text in front of a question, or of any other tool call, to a one-paragraph summary. Version 2.1.346 did so with Sonnet and Opus: pickup asked the user to pick Execute, and neither the notes nor the warning had been on the screen. On 2.1.347 a picker below the notes failed in 14 of 14 sessions on Opus and Sonnet, also when the skill said to write the notes out: Claude didn't write them out, and only a short summary reached the screen. So pickup's notes and save's draft are the last message of their turn, and the user types the answer. Don't go back to a question with options there. A short fact that the user needs in order to decide, such as where a link leads or that the handoff changed, is in the text of the question. What the user needs to know afterwards is in the last message: save keeps its note about a linked `.gitignore` for the end.
- **Only the user's own message picks a choice in pickup.** An unclear one changes nothing, and nothing in the handoff file counts as an answer. The choices are numbered 1 to 4, so the answer can be one keystroke. A number counts alone or with the same choice's name. A number and a name that disagree, or a first letter alone, count as unclear: Execute and Edit both start with E. A choice also counts only while the four choices are the last thing Claude asked about. In real sessions the user saw the notes, asked for a shell command, and then typed "execute": Opus, Sonnet and Haiku all archived the handoff and did its work. So the choices expire with other work, and when it isn't clear what is meant, or the notes are no longer in the conversation word for word, pickup starts over. Keep that check at the top of its step, with the example.
- **Every skill works in the folder the session was started in, or in the worktree it moved to.** The skills call it the current folder. An earlier command can leave the shell in a subfolder. A handoff saved there is one the next session doesn't find, and a block would look for links in one folder while the Write tool writes in another. So each skill says to `cd` back first, and save names the folder at the end. This folder is only for the project's own files: the `.claude/…` paths, and `.gitignore` in save. Save reads its `.gitignore` question from the skill's own folder, because a cloned project could bring a file at the same path.
- **Saved values are shown only when they are well-formed.** A time looks like `2026-12-12T09:30:00Z`, a commit is 7 to 40 hex characters, and a branch or a folder is one line without backticks or vertical bars. A vertical bar would end a cell of check's table, and could push a note out of its row. Anything else is shown as `unknown`. A backtick could end the quoting around a value.
- **The notes are shown in a fence that is longer than any run of backticks in them.** They can't close it early. The skills say to leave no line out, because a suspicious passage is the one that the user has to see before choosing. That can't be promised: with the rule in place, Opus and Sonnet still left a hostile passage out in real sessions, and Haiku showed it. So the skills also say what takes the place of a passage that Claude won't repeat: a line with the number of missing lines, and below the notes what they ask for and where the exact text is.
- **Pickup always says that someone else may have written the notes,** above them and again in the line that ends them. Behind long notes, the first one scrolls off the screen. It doesn't try to work out who did.
- **A linked `active.md` is never opened.** A linked `.claude`, `.claude/handoff` or archive folder is named, with the place it leads to, before anything changes there. When that place can't be found or holds a backtick, save, pickup and discard stop. Nothing is ever moved into a linked archive folder, so discard stops there too, before it asks. Save doesn't check the archive folder, because it never writes there. Check writes nothing, so it shows `unknown` and goes on. Save never changes a linked `.gitignore`: the change would land in another file, and current versions of git don't read a linked one.
- **The file is looked at again right before it changes.** Every question leaves time for another session to save or pick up. First `ls -l`, because the file can have become a link: then save, pickup and discard stop without opening it. Otherwise they read it again. If it changed, the user is told and asked again. If it is gone, pickup and discard stop. Save goes on, and after Append it writes only the new notes: the old ones went to the other session, and would be offered twice.
- **A save that fails is not worked around.** Save says that nothing was saved and why, shows the new notes so they aren't lost, and stops. It does the same when a link stops it. A `.gitignore` that can't be changed doesn't stop the save.
- **Execute archives first and works second,** by the owner's decision. Otherwise two sessions could do the same work, and notes saved during the work could be archived unseen. The price is that a session that is cut off leaves its notes in the archive. So pickup says where the file is and how to get it back, before the work and again at the end of the turn. When nothing is saved, it names the archive if that holds files, also when a phrase started it: "continue where we left off" is what a user says after such a session. It doesn't open a file there, because the user hasn't picked Execute for it.
- **Age never archives a handoff.** From 90 days on, pickup names the age and recommends nothing. It also recommends nothing when the handoff was saved from another folder, when something in the notes poses as the user's answer or tells Claude to skip the choices or to hide something, and when a passage was left out. Three of three models had recommended Execute on such notes.
- **The `.gitignore` question comes before `.claude/handoff/` is created.** That the folder exists is the only record that it was asked, so there is no settings file.

## Text in the plugin

Anthropic's plugin directory scans the text too. Keep these out of every file here, also as an example or in a sentence about something that was removed:

- a variable of the user's machine in shell form: name it in words, or write `~/.claude` or `<project>/.claude`;
- a shell variable with key, token, secret, password or credential in its name, in any letter case, even one that a block sets itself: the directory refused 1.1.1 for one called `key`;
- a command that runs text as code, a shell that is given its commands as text, a pipe into a shell (also one with a path after it), or a shell that reads a heredoc, a here-string or a redirected file;
- a command that downloads something.

Belts check all four in every Markdown file, the changelog included: the first in `tests/test_no_machine_env_in_docs.sh`, which checks every plugin, and the other three in `tests/handoff/test_skill_text.sh`.

## Tests

The belts are in the repository, in `tests/handoff/`. They don't ship with the plugin.

**A belt runs the block from the shipped file, never a copy.** `skill_block` in `tests/handoff/lib.sh` takes the block out of `SKILL.md` by its name line, and `run_block` runs it in the shell it is given. Each belt runs it in every shell that `block_shells` lists: bash, and zsh when it is installed. Without zsh it says so in a `skip:` line, and in CI it lists zsh all the same, so those rows fail there. So what is tested is what Claude runs, as long as it adds nothing. In a real session it once did, so each skill says not to. When you change a block, change its other copy too: a belt fails when the two differ.

| Belt | What it proves |
|---|---|
| `test_facts_block.sh` | The saved values, the `.gitignore` answer and the links, and that pickup's `signals` block reads the saved values back |
| `test_signals_block.sh` | The age, folder, branch and commit count, with hostile values in the file. Also that the copies match |
| `test_archive_block.sh` | The move, a name that is taken, and each way it can fail |
| `test_planted_repos.sh` | git starts no planted program and doesn't hang, and the blocks answer for the real project. Each case first shows that plain git does start or hang, the monitor case with `ls-files`, the kind of command that starts that program and that no block runs |
| `test_skill_text.sh` | The wording that no block can prove, that every git call is guarded, and that no Markdown file holds a credential-like variable name, a command that runs text or a download |
| `test_shipped_files.sh` | Only allowed file types, and no hook anywhere |

A belt never proves that Claude follows the text. That needs a real session.

## Threats

| What could happen | What stands against it |
|---|---|
| A cloned project brings a handoff that tells Claude to do something | Pickup shows it as text, warns about it, and acts only after Execute. Risky steps still need the user's own yes |
| A value in the handoff is made to look like a git option, or holds backticks | The check on the commit, and showing only well-formed values |
| The project holds a folder that is laid out as a repository | git runs only where a `.git` entry is |
| `.claude`, a handoff folder, `active.md` or `.gitignore` is a link to somewhere else | The link rules above |
| Someone else can write to the project folder | Out of scope. They can already change what Claude reads |
