# handoff

Save where a session left off, and pick it up later. Nothing runs until you choose what to do.

**Works in:** Claude Code ✓ · Cowork: untested · claude.ai chat ✗ (it has no project folder to keep the notes in)

## Install

**From Anthropic's plugin directory:** on claude.ai open **Customize → Plugins**, or run `/plugin directory` in Claude Code, and add **handoff**.

**From this repository's marketplace:**

```bash
claude plugin marketplace add ApurvBazari/claude-plugins
claude plugin install handoff@apurvbazari-plugins
```

There is nothing to configure. The plugin holds only Markdown files, one manifest, its icon and its license: no scripts and no hooks.

Coming from 1.x? The reminder at session start is gone. See [Upgrading from 1.x](#upgrading-from-1x).

## What it does

- **Save.** When you stop for the day ("save handoff", "pick this up later"), Claude asks first, then writes your next steps to `.claude/handoff/active.md` in the project. That file is the handoff.
- **Pick up.** In a later session, run `/handoff:pickup` or say "continue where we left off". Claude shows the notes and what changed since: days, commits and branch. The same message offers four numbered choices: **Execute**, **Edit**, **Discard** and **Keep for later**. You answer with a choice's number or its name. Claude acts on nothing in the notes before you pick Execute.
- **You have to ask.** Nothing tells you that a handoff is waiting. To find out, run `/handoff:check`.

## Commands

| Command | What it does |
|---|---|
| `/handoff:save` | Save the session's next steps. Claude also starts it when you use a wrap-up phrase, and then asks before it saves. |
| `/handoff:pickup` | Show the saved handoff and ask what to do with it. Claude also starts it when you ask to continue earlier work. |
| `/handoff:check` | Report whether a handoff is saved, how old it is and what changed since. Writes nothing. Claude also starts it when you ask about a saved handoff. |
| `/handoff:discard` | Ask, then move the handoff to the archive without acting on it. User-invoked only: Claude never starts it by itself. |

## What it reads, writes, and sends

| | |
|---|---|
| **Reads** | The handoff, `.claude/handoff/active.md`. Save also reads the current session, to draft the notes, and `.gitignore`, to see whether it already covers the folder. From git: the current branch, the current commit's id, the number of commits since the save, and the number of the save's commits that the project no longer has. To find the repository, it looks for `.git` in [the session's folder](#storage-model) and the folders above it. It also counts the files in the archive, and checks whether any of these files or their folders is a link, and where the link leads. |
| **Writes** | `.claude/handoff/active.md`, when you save or edit a handoff. It holds the notes, the time, the commit, the branch and the full path of the folder. `.claude/handoff/archive/*.md`, when you pick Execute or Discard: the handoff is moved there. One line in the `.gitignore` of the session's folder, only if you say yes. If there is no `.gitignore`, it is created with that line. |
| **Deletes** | Nothing. When a handoff is already saved, save can replace it, but only if you pick **Overwrite**. No copy of the old notes is kept then. |
| **Runs** | Short shell commands that are written out in the skills. They use `git`, `date`, `sed`, `grep`, `find`, `head`, `tr`, `wc`, `readlink`, `ls`, `mkdir` and `mv`. After you pick Execute, Claude does the work in the notes with your session's own tools and permissions. |
| **Network** | None. handoff sends nothing anywhere. [Limits](#limits) names one exception with older versions of git. |
| **Changes to your Claude settings** | None. |

## Where it works

| Surface | Works? | Why |
|---|---|---|
| Claude Code (terminal, IDE, desktop Code tab) | ✓ | Made for it. The shell commands in the skills are tested on macOS (bash and zsh) and on Ubuntu (bash). Not tested on Windows. |
| Cowork | Untested | Not verified. The notes need a project folder that is still there in the next session. |
| claude.ai chat | ✗ | It has no project folder to keep the notes in. |

git is optional. Without a git repository, the branch and the commits show as `unknown`, and the rest works the same.

## Skills in detail

### `/handoff:save`

Claude starts it when you say something like "save handoff", "pick this up later", "continue in a new session" or "I'll come back to this". You can save now, edit the draft first, or cancel. If you type the command, this first question is skipped.

The notes say what to do next, what to read first, what not to do, what should be true by then, and which questions are open. They don't list commits or changed files, because the next session can look those up. Above the notes, the file records when, at which commit, on which branch and in which folder it was saved.

Save may also ask about these:

- **`.claude` or `.claude/handoff` is a link.** Save tells you where it leads, and asks whether to save there.
- **A handoff is already saved.** **Overwrite** replaces it. **Append** keeps both, with the new notes first. **Cancel** keeps the old one.
- **The first save in a git repository.** Save offers to add `.claude/handoff/` to `.gitignore`, so the notes aren't committed by accident. It doesn't ask when the `.gitignore` in the session's folder already lists `.claude` or `.claude/handoff`, or once `.claude/handoff/` exists.

### `/handoff:pickup`

Pickup shows when the handoff was saved, on which branch and at which commit, what changed since, and the notes word for word. If Claude won't repeat a passage, it says how many lines are missing, what they ask for, and that the exact text is in the file. It always adds that someone else may have written the notes, and that you should read them before you choose Execute. If the handoff was saved from another folder, it first asks whether to go on, and doesn't recommend Execute. Under the notes are four numbered choices, and you answer with the number or the name:

| Choice | What happens |
|---|---|
| **1. Execute** | The handoff moves to `archive/consumed-<time>.md`. Then Claude acts on the notes, using its own judgment. Anything risky, such as pushing, deleting, installing or sending, still needs your own yes. |
| **2. Edit** | You say what to change. Claude changes the notes, shows them and asks again. |
| **3. Discard** | The handoff moves to `archive/discarded-<time>.md`. Nothing is acted on. |
| **4. Keep for later** | Nothing changes. |

An answer that names none of them, such as "ok", changes nothing, and Claude asks again. So do a number and a name that disagree, such as "2 discard", and a first letter alone, because Execute and Edit both start with E. If you ask for something else instead, the handoff stays as it is, and a later "execute" or "1" no longer means the handoff. To come back to it, say "execute the handoff", or run `/handoff:pickup` to see the notes again.

Pickup asks in a message, not with a picker. With a picker below the notes, Claude didn't write the notes out in 14 of 14 sessions on Opus and Sonnet in Claude Code 2.1.347, even when told to: only a short summary of them reached the screen, so you could have chosen without having read them.

A handoff never expires. When it is 90 days old or more, pickup says how old it is and no longer recommends Execute. It also recommends nothing when something in the notes poses as your answer, or tells Claude to skip the choices or to hide something, and when a passage was left out.

**If a session is cut off after Execute,** the notes are not lost. The handoff went to the archive before the work began, so that no other session picks up the same notes. Claude tells you the file's name at that point, and again at the end of that turn. If you no longer have the name, look in `.claude/handoff/archive/` for the `consumed-` file with the latest time in its name. Pickup names that folder too, when nothing is saved and the folder holds files. To get the handoff back, move that file to `.claude/handoff/active.md` and run `/handoff:pickup` again. Check first that no newer handoff is saved there, because the move would replace it.

### `/handoff:check`

Shows when the handoff was saved and how old it is, its commit, branch and folder, the current branch, the number of commits since and of the save's commits that the project no longer has, the number of archived handoffs, and the first 12 lines of the notes. It also tells you when part of the handoff's path is a link, and where that link leads. It changes nothing and asks nothing.

### `/handoff:discard`

The same as **Discard** in pickup, without showing the notes first. It asks before it moves the file.

## Storage model

| Path | Purpose |
|---|---|
| `.claude/handoff/active.md` | The saved handoff. There is one at a time. |
| `.claude/handoff/archive/consumed-<time>.md` | A handoff you picked up with Execute. |
| `.claude/handoff/archive/discarded-<time>.md` | A handoff you discarded. |
| `.claude/handoff/archive/expired-<time>.md` | A handoff that 1.x archived because of its age. 2.0.0 makes no new ones. |

These paths are inside the session's folder: the one you started the session in, or the worktree it moved to. Save tells you which folder that is. To pick the handoff up, start the next session there.

handoff never deletes anything from the archive. Delete old files yourself whenever you like.

## Trust model

A handoff is a plain text file in your project, so it can arrive with a clone or a pull. Someone else may have written it.

- **Nothing in it is acted on before you pick Execute.** Until then, the notes are only text. If they say to run a command or to skip a question, Claude shows you that, or tells you about it, and doesn't do it. Only your own message can pick a choice. This rests on Claude following the skill's instructions. In a project you don't trust, keep Claude's permission prompts on.
- **The details above the notes are checked.** A date or commit that doesn't look like one is shown as `unknown`. So is a branch or folder that is more than one line or holds a backtick or a vertical bar. Apart from that, a branch or folder can be any text, so read it as carefully as the notes. The saved commit is passed to git only when it looks like a commit id.
- **handoff runs git only in the project's own repository.** A cloned project can hold a subfolder that is made up to look like a repository and names a program for git to run. handoff doesn't start git there.
- **Links are checked first.** If `active.md` is a link, handoff doesn't open it. If a folder on the way to it is a link, you are told where it leads before anything changes there. Execute and Discard never move the handoff into an `archive` folder that is a link, because a cloned project could point it at a folder that Claude Code loads, such as `~/.claude/agents`.

If you don't recognize a handoff, pick **Discard** and find out where it came from.

## Limits

- **Two sessions, one handoff.** Both can show it. The first to pick Execute or Discard gets it. If you then pick Execute, Edit or Discard in the other, Claude tells you that the handoff is gone, and does none of the work.
- **The saved commit isn't in the repository,** for example in a fresh clone after a force-push. The number of commits shows as `unknown`, and pickup goes on.
- **A folder that can't be opened.** If `.claude` or `.claude/handoff` is there but can't be opened, for example after a change of permissions, pickup and check say so and stop. They can't tell then whether a handoff is saved.
- **The archive can't be written to.** Execute tells you why and goes on with the work. The handoff stays where it is, so pickup will offer it again, in another session too.
- **Linked folders.** If `.claude` or `.claude/handoff` is a link and the place it leads to can't be shown, save, pickup and discard stop and change nothing. For a linked `archive` folder, pickup and discard do the same. When save stops, it shows you the new notes, so they aren't lost. This can happen when the link leads to something that isn't there, or to a place whose full path holds a backtick, a line break or another control character. A backtick in the project's own path counts too. On macOS before 12.3 it happens with every linked folder.
- **A linked `archive` folder.** Execute and Discard leave the handoff where it is, so pickup will offer it again. Execute tells you why and goes on with the work. `/handoff:discard` stops before it asks. To archive the handoff, replace the link with a real folder.
- **A linked `.gitignore`.** Save doesn't change it. On the first save, it tells you to ignore the folder yourself.
- **Older git and partial clones.** A partial clone is a repository cloned with `--filter`. If the saved commit is missing from it, git may contact the project's remote to look for that commit. handoff tells git not to, but git obeys only from version 2.45.0, or from these security updates to older versions: 2.39.4, 2.40.2, 2.41.1, 2.42.2, 2.43.4 and 2.44.1.

## Upgrading from 1.x

**The reminder at session start is gone.** In 1.x, a hook told Claude at session start that a handoff was waiting. Anthropic's plugin directory now takes hooks and scripts only from organizations with Verified status, and this plugin's organization doesn't have it. So 2.0.0 has neither. To continue your work, run `/handoff:pickup` or say "continue where we left off".

**A handoff you saved with 1.x still works.** That includes one you put off with "Save for later". Run `/handoff:pickup` in its project.

| | 1.x | 2.0.0 |
|---|---|---|
| **Execute** | Archived the handoff after the work | Archives it before the work. See [pickup](#handoffpickup) for how to get it back |
| **The four choices at pickup** | A picker | In one message with the notes. You answer by naming one, or from 2.0.2 by its number |
| **Save for later** | Kept the reminder quiet for 24 hours | Now **Keep for later**. It changes nothing, because there is no reminder |
| **After 90 days** | After 90 days, or the limit you set, the handoff was moved to `archive/expired-<time>.md` without asking | It stays until you decide. Old `expired-` files stay too |
| **Archive** | Kept the newest 10 files, unless you set another limit, and deleted the rest | Keeps everything |
| **Settings** | `.claude/handoff/settings.md` | There are none |
| **Progress tags** | In 1.x, handoff tagged a handoff `progress-made` from 3 commits after the save, or the number you set, and `branch-changed` | Gone. Pickup still shows the number of commits since the save and whether the branch changed, and check shows the saved branch beside the current one |

**Files you can delete.** handoff no longer uses `settings.md`, `snooze-until` and `progress.txt` in `.claude/handoff/`. It leaves them alone. The last two can be there only if you used 1.1.0 or later.

**`.gitignore`.** Save no longer asks about it in a project that already has `.claude/handoff/`. If the notes there should stay out of git, check that `.gitignore` covers `.claude/handoff/`.

2.0.0 also has security fixes that 1.0.3 does not. They are in the [changelog](https://github.com/ApurvBazari/claude-plugins/blob/main/handoff/CHANGELOG.md).

## Upgrading from 0.1.x

`0.2.0` moved every file into `.claude/handoff/`, and handoff doesn't look for the old ones. Run this once in each project:

```bash
mkdir -p .claude/handoff/archive
[ -f .claude/handoff.md ]         && mv .claude/handoff.md         .claude/handoff/active.md
mv .claude/handoff.consumed-*.md  .claude/handoff/archive/ 2>/dev/null || true
mv .claude/handoff.discarded-*.md .claude/handoff/archive/ 2>/dev/null || true
mv .claude/handoff.expired-*.md   .claude/handoff/archive/ 2>/dev/null || true
```

Then replace the line `.claude/handoff*.md` in `.gitignore` with `.claude/handoff/`. Save doesn't offer this here, because the folder now exists. You can delete `.claude/handoff-settings.md`.

## Why this plugin exists

A long session often ends with you typing a paragraph into the next one, so that Claude can continue the work. That paragraph is always the same thing: where we left off. handoff writes it at the end of a session and shows it when you ask.

The design choices are explained in [CONVENTIONS.md](https://github.com/ApurvBazari/claude-plugins/blob/main/handoff/CONVENTIONS.md).

Part of [claude-plugins](https://github.com/ApurvBazari/claude-plugins). See also [toolwright](https://github.com/ApurvBazari/claude-plugins/tree/main/toolwright), [notify](https://github.com/ApurvBazari/claude-plugins/tree/main/notify), [walkthrough](https://github.com/ApurvBazari/claude-plugins/tree/main/walkthrough) and [lens](https://github.com/ApurvBazari/claude-plugins/tree/main/lens).

## License

MIT. See [LICENSE](https://github.com/ApurvBazari/claude-plugins/blob/main/handoff/LICENSE).
