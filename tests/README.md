# Tests

Shell belts for the plugins and the repo's own tooling. CI runs the whole suite on pushes and pull
requests to `main` and `develop` (`.github/workflows/validate.yml`).

## Running

```bash
bash tests/run-all.sh                    # every belt, one at a time
bash tests/run-all.sh --list             # name every belt and run none
bash tests/<area>/test_<name>.sh         # one belt
```

`run-all.sh` ends with `Ran N belt script(s); M failed.` and exits non-zero when any belt fails.

## What counts as a belt

`run-all.sh` asks git, not the file system: it runs every **tracked** `tests/**/test_*.sh`,
`tests/**/test-*.sh` and `tests/**/*-smoke.sh`, except `lib.sh`, `run.sh` and `run-all.sh`. A
sourced helper must not match those names (see `tests/release-docs/helpers.sh`).

A new belt that is not staged (`git add`) is invisible to the runner. It neither runs nor fails, so a
belt you have not staged proves nothing.

## The belt count

The suite runs **77** belts.

`tests/test_belt_count.sh` counts what `run-all.sh --list` prints and fails when the line above
disagrees. A commit that adds or removes a belt updates the number here in the same commit.

## Belts never reach real tools

A belt must never run the real `claude` CLI, or any other real tool with side effects (`gh`, a deploy
CLI). A belt that needs such a tool puts a stub ahead of it on `PATH`. When you run belts locally, use
the locked `PATH` below, so a belt that forgets its stub fails instead of calling the real tool.

### The locked PATH

It holds the standard system folders and the tools below, and no `claude`, `gh` or deploy CLI:

| Tool | Without it |
|---|---|
| `git` | the runner finds no belts |
| `jq` | many belts fail, and `tests/lens/test_capability.sh` skips part of its check |
| `python3` with PyYAML | `tests/ci/test-workflow-contracts.sh` and `tests/toolwright/test_toolwright_text.sh` fail |
| jsonschema in the same `python3` | `tests/lens/test_schema_types.sh` and `tests/lens/test_verify_votes.sh` skip their schema checks and still pass |
| `node` | `tests/release-docs/test_render_check.sh` fails, and the belts in `tests/walkthrough/` skip their script checks and still pass |
| Google Chrome or Chromium | the belts that render pages skip those cases and still pass, but fail in CI. On macOS the scripts find Google Chrome in the Applications folder; elsewhere it must be on the `PATH` |

A belt that skips still passes, so a missing tool can look like a clean run: search the output for
`skip`, in any letter case. No belt runs ShellCheck; CI runs it as a check of its own.

Leave out every folder that also holds one of those CLIs. A package manager's `bin` folder often does,
and so does the folder `node` is installed in, because global npm packages land beside it. Link the
single tools into a new folder instead:

```bash
py="<the path of a python3 that has PyYAML and jsonschema>"
bin="$(mktemp -d)"
for t in git jq node; do ln -s "$(command -v "$t")" "$bin/$t"; done
printf '#!/bin/sh\nexec "%s" "$@"\n' "$py" > "$bin/python3" && chmod +x "$bin/python3"
locked="$bin:/usr/bin:/bin"

env PATH="$locked" sh -c 'for t in claude gh; do command -v "$t"; done'   # must print nothing
env PATH="$locked" python3 -c 'import yaml, jsonschema'                   # must print nothing
env PATH="$locked" bash tests/run-all.sh
```

`python3` is a one-line script, not a link, because a virtual environment's `python3` loses its packages
when it is reached through a link. If the first check prints a path, a system folder holds that tool:
leave that folder out, and link the standard tools you need from it too.
