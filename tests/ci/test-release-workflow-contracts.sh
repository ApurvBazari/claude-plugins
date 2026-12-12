#!/usr/bin/env bash
# test-release-workflow-contracts.sh — contracts for release.yml, the one workflow with a write token for
# the repository's contents.
#
# Read from the parsed YAML:
#   - what starts it, and the job's `if:`, which lets only main through: a push that passed CI, or a start by hand
#   - its permissions and concurrency, and that it watches ci.yml by the name ci.yml has
#   - the checkout, and every step in order with its exact `if:` and `env:`: which steps a dry run and a commit
#     that isn't main's tip skip, which ones run after a failed publish, and which get the token
#   - no `continue-on-error`, no shell but the default `bash -e`, and no script behind a pipe, because that
#     shell has no pipefail
# Executed from their `run` text, with a stub git and a stub publish script: the tip check, the plan, the
# publish step and the list of what was published.
# It does not prove what publish-release.sh and open-back-merge.sh do; they have belts of their own. Nor does
# it prove how GitHub evaluates the conditions.
# Requires bash, and python3 with PyYAML.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

# -B: no __pycache__ beside the shared module.
python3 -B - "$ROOT" <<'PY'
import functools, pathlib, re, sys

root = pathlib.Path(sys.argv[1])
sys.path.insert(0, str(root / "tests" / "ci"))
from workflow_contracts import check, command, condition, execute, keys, load, triggers

PUBLISH = ".github/scripts/publish-release.sh"
BACK_MERGE = ".github/scripts/open-back-merge.sh"
PERMISSIONS = {"contents": "write", "pull-requests": "write"}
# Without `queue: max`, a newer run replaces the one that waits, and a run whose job the `if:` skips does too.
CONCURRENCY = {"group": "release", "cancel-in-progress": False, "queue": "max"}
JOB_IF = ("(github.event_name == 'workflow_dispatch' && github.ref == 'refs/heads/main') || "
          "(github.event_name == 'workflow_run' && github.event.workflow_run.event == 'push' && "
          "github.event.workflow_run.head_branch == 'main' && github.event.workflow_run.conclusion == 'success')")
# On a workflow_run, github.sha is main's newest commit, which CI may not have checked.
COMMIT = "${{ github.event.workflow_run.head_sha || github.sha }}"
CHECKOUT_WITH = {"ref": COMMIT, "fetch-depth": 0}  # no persist-credentials: the tags are pushed with them
TOKEN = {"GH_TOKEN": "${{ secrets.GITHUB_TOKEN }}"}
TIP = "steps.tip.outputs.current == 'true'"
REAL = f"{TIP} && !inputs.dry_run"
# Every step in order: its name, its exact `if:`, and its exact `env:`.
STEPS = [
    ("Check out the released commit", None, {}),
    ("Check that it is still the tip of main", None, {}),
    ("Start an empty list of what gets published", TIP, {}),
    ("Show the plan", TIP, TOKEN),
    ("Publish the tags and Releases", REAL, TOKEN),
    ("List what was published", f"always() && {REAL}", {}),
    ("Open the back-merge PR", f"!cancelled() && {REAL}", TOKEN),
]
BANNED_KEYS = {"continue-on-error", "shell", "defaults"}

SHA, NEWER = "a" * 40, "b" * 40
# Where the steps find their files, relative to the scratch folder they run in.
ENV = {"COMMIT": SHA, "RUNNER_TEMP": ".", "GITHUB_STEP_SUMMARY": "summary"}

def stub(name, body):
    """A program that adds its name and arguments to $CALLS, then runs `body`."""
    return f'#!/bin/sh\necho "{name} $*" >> "$CALLS"\n{body}\n'

# The four functions below return what a step gets wrong, as a list. Their answer depends only on the text,
# so each text is executed once however many mutants leave it alone.

@functools.lru_cache(maxsize=None)
def tip_faults(script):
    faults = []
    line = f"printf '%s\\trefs/heads/main\\n'"
    for label, body, want in (
            ("the commit is the tip", f"{line} {SHA}", "current=true\n"),
            ("main has moved on", f"{line} {NEWER}", "current=false\n")):
        rc, out, after = execute(script, ENV, {"bin/git": stub("git", body)})
        if (rc, after["output"], after["calls"]) != (0, want, "git ls-remote origin refs/heads/main\n"):
            faults.append(f"the tip step exits {rc} when {label}, writes {after['output']!r} and calls {after['calls']!r}")
        if ("::notice::" in out) != (want == "current=false\n"):
            faults.append(f"the tip step prints the wrong notice when {label}: {out!r}")
    for label, body in (
            ("the lookup fails", "exit 128"),
            ("the lookup fails after it printed the tip", f"{line} {SHA}; exit 128"),
            ("origin has no main", ":"),
            ("the answer isn't a commit", "echo maintenance")):
        rc, _, after = execute(script, ENV, {"bin/git": stub("git", body)})
        if rc == 0 or after["output"]:
            faults.append(f"the tip step exits {rc} and writes {after['output']!r} when {label}")
    return faults

@functools.lru_cache(maxsize=None)
def plan_faults(script):
    faults = []
    plan = "create lens-v9.9.9\\nlatest lens-v9.9.9\\n"
    rc, out, after = execute(script, ENV, {PUBLISH: stub("publish", f"printf '{plan}'")})
    if (rc, after["calls"]) != (0, f"publish --plan --commit {SHA}\n"):
        faults.append(f"the plan step exits {rc} and calls {after['calls']!r}")
    for where, text in (("log", out), ("job summary", after.get("summary", ""))):
        if "create lens-v9.9.9\nlatest lens-v9.9.9\n" not in text:
            faults.append(f"the plan is missing from the {where}")
    rc, _, _ = execute(script, ENV, {PUBLISH: stub("publish", f"printf '{plan}'; exit 1")})
    if rc == 0:
        faults.append("the plan step passes when the plan fails")
    return faults

@functools.lru_cache(maxsize=None)
def publish_faults(script):
    faults = []
    calls = ("git config --local user.name github-actions[bot]\n"
             "git config --local user.email 41898282+github-actions[bot]@users.noreply.github.com\n"
             f"publish --publish --commit {SHA}\n")
    for label, ending, passes in (("works", ":", True), ("fails after one Release", "exit 1", False)):
        rc, _, after = execute(script, ENV, {
            "bin/git": stub("git", ":"), "published": "",
            PUBLISH: stub("publish", f"echo 'a message' >&2; echo 'published lens-v9.9.9'; {ending}")})
        if (rc == 0) != passes:
            faults.append(f"the publish step exits {rc} when the script {label}")
        if after["calls"] != calls:
            faults.append(f"the publish step must set the bot's identity in this repository, then publish — it calls {after['calls']!r}")
        if after["published"] != "published lens-v9.9.9\n":
            faults.append(f"the publish step leaves {after['published']!r} in the list when the script {label}")
    return faults

@functools.lru_cache(maxsize=None)
def list_faults(script):
    faults = []
    for label, published, want in (
            ("two Releases", "published lens-v9.9.9\npublished notify-v9.9.9\n", "- lens-v9.9.9\n- notify-v9.9.9\n"),
            ("none", "", "published nothing")):
        rc, _, after = execute(script, ENV, {"published": published})
        if rc != 0 or want not in after.get("summary", ""):
            faults.append(f"the list step exits {rc} and writes {after.get('summary')!r} after {label}")
    return faults

def contracts(root):
    """Run every contract against the tree at `root`; return the list of faults. Most are a way to publish
    when nothing should be, or to stay green when something failed."""
    faults = []
    fail = faults.append
    path = root / ".github" / "workflows" / "release.yml"
    if not path.exists():
        return ["release.yml is missing"]
    wf = load(path)

    # --- what starts it ---
    on = triggers(wf)
    if set(on) != {"workflow_run", "workflow_dispatch"}:
        fail(f"release.yml must be started by workflow_run and workflow_dispatch only — got {sorted(on)}")
    ci_name = load(root / ".github" / "workflows" / "ci.yml").get("name")
    if on.get("workflow_run") != {"workflows": [ci_name], "types": ["completed"], "branches": ["main"]}:
        fail(f"release.yml must start when ci.yml's workflow, `{ci_name}`, completes on main — got {on.get('workflow_run')}")
    inputs = (on.get("workflow_dispatch") or {}).get("inputs") or {}
    dry_run = {k: v for k, v in (inputs.get("dry_run") or {}).items() if k != "description"}
    if set(inputs) != {"dry_run"} or dry_run != {"type": "boolean", "default": True}:
        fail(f"release.yml must have one input, dry_run, a boolean that is true by default — got {inputs}")

    # --- what it may do, and one at a time ---
    if wf.get("permissions") != PERMISSIONS:
        fail(f"release.yml permissions must be exactly {PERMISSIONS} — got {wf.get('permissions')}")
    if wf.get("concurrency") != CONCURRENCY:
        fail(f"release.yml concurrency must be exactly {CONCURRENCY} — got {wf.get('concurrency')}")
    banned = BANNED_KEYS & set(keys(wf))
    if banned:
        fail(f"release.yml must not use {sorted(banned)}: a failed command must always fail the job")

    # --- the job ---
    jobs = wf.get("jobs") or {}
    if set(jobs) != {"release"}:
        return faults + [f"release.yml must have exactly one job, release — got {sorted(jobs)}"]
    job = jobs["release"]
    if condition(job) != JOB_IF:
        fail(f"release.yml job if: is not the expected expression\n      want: {JOB_IF}\n      got:  {condition(job)}")
    if "permissions" in job:
        fail("release.yml's job must not set its own permissions (they replace the workflow's)")
    if type(job.get("timeout-minutes")) is not int:
        fail("release.yml's job has no timeout-minutes")
    for where, got, want in (("workflow", wf.get("env"), None), ("job", job.get("env"), {"COMMIT": COMMIT})):
        if got != want:
            fail(f"release.yml's {where}-level env must be exactly {want}: the token goes on the steps that use it — got {got}")

    # --- its steps ---
    steps = job["steps"]
    if [s.get("name") for s in steps] != [name for name, _, _ in STEPS]:
        return faults + [f"release.yml's steps must be exactly {[name for name, _, _ in STEPS]} — got {[s.get('name') for s in steps]}"]
    for step, (name, want_if, want_env) in zip(steps, STEPS):
        if condition(step) != want_if:
            fail(f"release.yml step `{name}` must have exactly the if: {want_if} — got {condition(step)}")
        if (step.get("env") or {}) != want_env:
            fail(f"release.yml step `{name}` must have exactly the env {want_env} — got {step.get('env')}")
        # The default shell has no pipefail, so a pipe passes when the script in front of it fails.
        if re.search(r"(publish-release|open-back-merge)\.sh", command(step)) and re.search(r"(?<!\|)\|(?!\|)", command(step)):
            fail(f"release.yml step `{name}` runs a script and has a pipe, which would hide the script's failure")
    checkout, tip, empty, plan, publish, listing, back_merge = steps
    if not str(checkout.get("uses", "")).startswith("actions/checkout@") or checkout.get("with") != CHECKOUT_WITH:
        fail(f"release.yml must check out with exactly {CHECKOUT_WITH} — got {checkout.get('uses')} with {checkout.get('with')}")
    if tip.get("id") != "tip":
        fail(f"release.yml's tip step must have id: tip, which the other steps read — got {tip.get('id')}")
    # open-back-merge.sh refuses a list that is missing, so it exists before anything can fail.
    if command(empty) != ': > "$RUNNER_TEMP/published"':
        fail(f"release.yml must start the list as an empty file — got `{command(empty)}`")
    if command(back_merge) != f'{BACK_MERGE} "$COMMIT" "$RUNNER_TEMP/published"':
        fail(f"release.yml must open the back-merge PR with the commit and the list — got `{command(back_merge)}`")
    for step, step_faults in ((tip, tip_faults), (plan, plan_faults), (publish, publish_faults), (listing, list_faults)):
        for why in step_faults(command(step)):
            fail(f"release.yml: {why}")
    return faults

# Each mutant breaks a workflow by editing it: file, old text, new text, label, the message it must be
# rejected with.
MUTANTS = []
STEP = "      - name: {}\n"

def release(old, new, label, message):
    MUTANTS.append(("release.yml", old, new, label, message))

# what starts it
release("conclusion == 'success'", "conclusion != 'failure'", "runs after a cancelled CI run", "job if: is not the expected expression")
release("workflow_run.event == 'push'", "workflow_run.event == 'pull_request'", "runs after a pull request's CI", "job if: is not the expected expression")
release("        default: true\n", "        default: false\n", "a start by hand publishes by default", "a boolean that is true by default")
release("        type: boolean\n", "        type: string\n", "`false` arrives as text", "a boolean that is true by default")
release("    branches: [main]\n", "", "starts after CI on any branch", "must start when ci.yml's workflow")
release("\non:\n", "\non:\n  push:\n", "starts without waiting for CI", "must be started by workflow_run and workflow_dispatch only")
MUTANTS.append(("ci.yml", "name: CI\n", "name: Build\n", "ci.yml is renamed, so nothing starts the release", "must start when ci.yml's workflow, `Build`"))

# what it may do
release("  pull-requests: write\n", "  pull-requests: write\n  actions: write\n", "asks for another permission", "permissions must be exactly")
release("    runs-on:", "    permissions: write-all\n    runs-on:", "the job sets its own permissions", "must not set its own permissions")
release("cancel-in-progress: false", "cancel-in-progress: true", "a newer run cancels a release halfway", "concurrency must be exactly")
release("  queue: max\n", "", "a newer run replaces the one that waits", "concurrency must be exactly")
release("    env:\n      COMMIT:", "    env:\n      GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}\n      COMMIT:", "every step gets the token", "job-level env must be exactly")
release("    timeout-minutes:", "    # timeout-minutes:", "no time limit", "has no timeout-minutes")
release(STEP.format("Publish the tags and Releases"), STEP.format("Publish the tags and Releases") + "        continue-on-error: true\n", "a failed publish is green", "must not use ['continue-on-error']")

# the commit
release("          ref: ${{ github.event.workflow_run.head_sha || github.sha }}\n", "", "checks out main's newest commit, not the one CI checked", "must check out with exactly")
release("          fetch-depth: 0\n", "          fetch-depth: 0\n          persist-credentials: false\n", "the tags can't be pushed", "must check out with exactly")
release("refs/heads/main)\"\n", "refs/heads/main)\" || true\n", "a failed lookup is ignored", "when the lookup fails after it printed the tip")
release('if [ -z "$tip" ]; then', "if false; then", "no answer is read as `not the tip`", "and writes 'current=false\\n' when origin has no main")
release('if [ "$tip" = "$COMMIT" ]', 'if [ "$tip" != "$COMMIT" ]', "publishes an old commit", "when main has moved on")

# the plan, the publish and the list
release('--plan --commit "$COMMIT" > "$RUNNER_TEMP/plan"', '--plan --commit "$COMMIT" | tee "$RUNNER_TEMP/plan"', "a failed plan is hidden by a pipe", "step `Show the plan` runs a script and has a pipe")
release('--publish --commit "$COMMIT" > "$RUNNER_TEMP/published"', '--publish --commit "$COMMIT" > "$RUNNER_TEMP/published" || true', "a failed publish is ignored", "the publish step exits 0 when the script fails after one Release")
release("git config --local user.name", "git config --global user.name", "the identity is set for every repository", "must set the bot's identity in this repository")
release(f"        if: {REAL}\n", f"        if: {TIP}\n", "a dry run publishes", "step `Publish the tags and Releases` must have exactly the if:")
release("always() && ", "", "nothing is listed after a failed publish", "step `List what was published` must have exactly the if:")
release("s/^published /- /", "s/^published .*/- one/", "the list lacks the tags", "the list step exits 0 and writes")

# the back-merge
release("${{ !cancelled() && ", "${{ ", "a failed publish stops the back-merge", "step `Open the back-merge PR` must have exactly the if:")
release(f"!cancelled() && {REAL}", f"!cancelled() && {TIP}", "a dry run opens the back-merge PR", "step `Open the back-merge PR` must have exactly the if:")
release('open-back-merge.sh "$COMMIT" "$RUNNER_TEMP/published"', 'open-back-merge.sh "$COMMIT"', "the PR doesn't say what was published", "must open the back-merge PR with the commit and the list")
release('        run: \': > "$RUNNER_TEMP/published"\'\n', "        run: ':'\n", "no list after a failed plan", "must start the list as an empty file")

check("release.yml contracts", root, contracts, MUTANTS)
PY
