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

The suite runs **79** belts.

`tests/test_belt_count.sh` counts what `run-all.sh --list` prints and fails when the line above
disagrees. A commit that adds or removes a belt updates the number here in the same commit.

## Belts never reach real tools

A belt must never run the real `claude` CLI, or any other real tool with side effects (`gh`, a deploy
CLI). A belt that needs such a tool puts a stub ahead of it on `PATH`. When you run belts locally, use a
locked `PATH` with no real `claude` on it, so a belt that forgets its stub fails instead of calling the
real tool.
