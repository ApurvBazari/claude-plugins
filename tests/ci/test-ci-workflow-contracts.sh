#!/usr/bin/env bash
# test-ci-workflow-contracts.sh — contracts for ci.yml, whose last job is the one check branch
# protection requires, `CI gate`.
#
# Read from the parsed YAML:
#   - the workflow's name, triggers, permissions and concurrency, and the gate's name
#   - the gate waits for every other job, always runs, and is given all their results
#   - every job has a timeout, no job but the gate has an `if:`, and each checks out the commit under test
#   - each command and tool version listed below is exactly the one that runs, and its step is never
#     skipped, except the slow belts when the scope step answers `false`, and the release preview on
#     anything but a PR to main
#   - the private-name list is written before the belts run
#   - no `continue-on-error`, and no shell but the default `bash -e`
# Executed from their `run` text: the gate, the scope step (did the docs tooling change), the strict
# loop, the release preview, and the step that writes the private-name list.
# It does not prove what the scripts behind those commands do; they have belts of their own.
# Requires bash, jq, and python3 with PyYAML.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

# -B: no __pycache__ beside the shared module.
python3 -B - "$ROOT" <<'PY'
import functools, json, pathlib, re, sys

root = pathlib.Path(sys.argv[1])
sys.path.insert(0, str(root / "tests" / "ci"))
from workflow_contracts import check, command, condition, execute, keys, load, triggers

CI_FEEDERS = ["checks", "tests", "docs-tests", "docs-settled"]  # the jobs the gate waits for
CI_TRIGGERS = {"push": {"branches": ["main", "develop"]},
               "pull_request": {"types": ["opened", "synchronize", "reopened"], "branches": ["main", "develop"]}}
# Pushes are grouped by run id, not by branch. GitHub keeps one pending run per group and cancels an
# older pending one even when cancel-in-progress is false, so two quick pushes would lose a run.
CI_CONCURRENCY = {"group": "ci-${{ github.event.pull_request.number || github.run_id }}",
                  "cancel-in-progress": "${{ github.event_name == 'pull_request' }}"}
CI_GATE_NAME = "${{ github.event_name == 'pull_request' && 'CI gate' || 'CI gate (push)' }}"
# Each job's checkout, `with` included. A `ref` would test other code than the change: `main` ignores it,
# and the PR's own head makes HEAD^1 its previous commit instead of the base branch. The jobs run the PR's
# code, and none uses git's credentials after the checkout.
CI_CHECKOUTS = {"checks": {"persist-credentials": False},
                "tests": {"persist-credentials": False},
                "docs-tests": {"fetch-depth": 2, "persist-credentials": False},
                "docs-settled": {"fetch-depth": 0, "persist-credentials": False}}
GUARDS = ["validate-manifests.sh", "check-structure.sh", "check-version-sync.sh", "check-references.sh",
          "run-ref-guards.sh", "check-sibling-probes.sh", "check-action-pinning.sh", "check-state-gitignore.sh"]
# The same eight, written out a second time on purpose: if a guard is dropped from both GUARDS and ci.yml,
# only this list still names it.
EXPECTED_GUARDS = {"check-action-pinning.sh", "check-references.sh", "check-sibling-probes.sh",
                   "check-state-gitignore.sh", "check-structure.sh", "check-version-sync.sh",
                   "run-ref-guards.sh", "validate-manifests.sh"}
SHELLCHECK_WITH = {"scandir": ".", "severity": "warning", "version": "v0.12.0"}
ANYWAY = "!cancelled()"
SLOW_BELTS = "bash tests/run-all.sh --only-slow"
FAST_BELTS = "bash tests/run-all.sh --skip-slow"
PUBLISH = ".github/scripts/publish-release.sh"
PREVIEW_ENV = {"GH_TOKEN": "${{ secrets.GITHUB_TOKEN }}", "TITLE": "${{ github.event.pull_request.title }}"}
# Commands that must be the whole `run` of exactly one step: an added `|| true` is not the same command.
CI_COMMANDS = [("checks", f".github/scripts/{g}") for g in GUARDS] + [
    ("checks", f"{PUBLISH} --check"),
    ("checks", "npm install --global @anthropic-ai/claude-code@2.1.314"),
    # Without jsonschema the lens schema belts skip their checks and pass.
    ("tests", "pip install jsonschema pyyaml"),
    ("tests", FAST_BELTS),
    ("docs-tests", SLOW_BELTS),
    ("docs-settled", "bash .claude/skills/release-docs/scripts/docs-detect.sh --range origin/main..HEAD --gate"),
]
# Keys that would let a step fail without failing its job, or run it in another shell than `bash -e`,
# which is what the executed steps below are tested with.
CI_BANNED_KEYS = {"continue-on-error", "shell", "defaults"}

# The five functions below return what a step gets wrong, as a list. Their answer depends only on the
# text, so each text is executed once however many mutants leave it alone.

@functools.lru_cache(maxsize=None)
def gate_faults(script):
    faults = []
    ok = {job: {"result": "success", "outputs": {}} for job in CI_FEEDERS}
    cases = [("every job succeeded", json.dumps(ok), True), ("there are no jobs", "{}", False),
             ("NEEDS is not JSON", "not JSON", False), ("NEEDS is empty", "", False)]
    cases += [(f"{job} reports {result}", json.dumps({**ok, job: {"result": result, "outputs": {}}}), False)
              for job in CI_FEEDERS for result in ("failure", "cancelled", "skipped")]
    for label, needs, passes in cases:
        rc, _, _ = execute(script, {"NEEDS": needs}, {})
        if (rc == 0) != passes:
            faults.append(f"the gate step exits {rc} when {label}")
    return faults

@functools.lru_cache(maxsize=None)
def scope_faults(script):
    faults = []
    tool = ".github/scripts/docs-tooling-changed.sh"
    def stub(body):
        return {tool: f'#!/bin/sh\necho "$@" >> "$CALLS"\n{body}\n'}
    # A push never asks the script. On a PR its answer is passed on as it is, and compared with HEAD^1.
    for label, event, files, want, calls in (
            ("on a push", "push", stub("echo true"), "run=false\n", ""),
            ("on a PR that changes the docs tooling", "pull_request", stub("echo true"), "run=true\n", "HEAD^1\n"),
            ("on a PR that leaves it alone", "pull_request", stub("echo false"), "run=false\n", "HEAD^1\n"),
            ("on a PR when the script prints nothing", "pull_request", stub(":"), "run=\n", "HEAD^1\n"),
            ("on a PR when the script prints something else", "pull_request", stub("echo maybe"), "run=maybe\n", "HEAD^1\n")):
        rc, _, after = execute(script, {"GITHUB_EVENT_NAME": event}, files)
        if (rc, after["output"], after["calls"]) != (0, want, calls):
            faults.append(f"the scope step {label} exits {rc}, writes {after['output']!r} and calls the script with {after['calls']!r}")
    for label, files in (("the script crashes after printing false", stub("echo false; exit 1")),
                         ("the script is missing", {})):
        rc, _, after = execute(script, {"GITHUB_EVENT_NAME": "pull_request"}, files)
        if rc == 0:
            faults.append(f"the scope step passes when {label} (it writes {after['output']!r})")
    return faults

@functools.lru_cache(maxsize=None)
def strict_faults(script):
    faults = []
    marketplace = ".claude-plugin/marketplace.json"
    claude = {"bin/claude": '#!/bin/sh\necho "$@" >> "$CALLS"\ncase "$3" in ./bad*) exit 1 ;; esac\n'}
    def listing(*names):
        return {marketplace: json.dumps({"plugins": [{"source": f"./{n}"} for n in names]})}
    # (case, files, passes, must print ::error::, plugins that must have been checked)
    for label, files, passes, error, checked in (
            ("every plugin is valid", {**claude, **listing("a", "b")}, True, False, ["a", "b"]),
            ("the first plugin fails", {**claude, **listing("bad", "b")}, False, False, ["bad", "b"]),
            ("the last plugin fails", {**claude, **listing("a", "bad")}, False, False, ["a", "bad"]),
            ("the CLI is not installed", listing("a", "b"), False, False, []),
            ("the marketplace lists no plugins", {**claude, **listing()}, False, True, []),
            ("the marketplace is not JSON", {**claude, marketplace: "not JSON"}, False, True, []),
            ("the marketplace is missing", claude, False, True, [])):
        rc, out, after = execute(script, {}, files)
        if (rc == 0) != passes:
            faults.append(f"the strict step exits {rc} when {label}")
        if error and "::error::" not in out:
            faults.append(f"the strict step prints no ::error:: when {label}")
        if after["calls"] != "".join(f"plugin validate ./{n} --strict\n" for n in checked):
            faults.append(f"the strict step checks the wrong plugins when {label}: {after['calls']!r}")
    return faults

@functools.lru_cache(maxsize=None)
def preview_faults(script):
    """The preview shows what it can, and never fails the job."""
    faults = []
    def stub(body):
        return {PUBLISH: f'#!/bin/sh\nprintf "%s|" "$@" >> "$CALLS"\n{body}\n'}
    title = 'lens 9.9.9 `id` $(id) "quoted"'
    def notices(out):
        return re.findall(r"^::notice(?: [^:]*)?::(.*)$", out, re.M)
    shown = ["create lens-v9.9.9", "release-only notify-v9.9.9", "latest lens-v9.9.9"]
    odd = ["exists handoff-v9.9.9", "create", "create lens-v9.9.9 now", "create ::error::x", "please create lens-v9.9.9", ""]
    def lines(texts):
        return "cat <<'PLAN'\n" + "\n".join(texts) + "\nPLAN"
    for label, body, want, warns in (
            ("the plan works", lines(shown), shown, False),
            ("nothing is to be published", lines(["exists lens-v9.9.9", "latest none"]), ["latest none"], False),
            ("the plan has odd lines", lines(odd + shown), shown, False),
            ("the plan prints nothing", ":", [], False),
            ("the plan fails", "echo '::error::no such tag' >&2; exit 1", [], True),
            ("the plan fails after it printed lines", lines(shown) + "\nexit 1", [], True)):
        rc, out, after = execute(script, {"TITLE": title}, stub(body))
        if rc != 0 or notices(out) != want or (re.search(r"^::warning::", out, re.M) is not None) != warns:
            faults.append(f"the preview step exits {rc} when {label}, and prints {out!r}")
        if after["calls"] != f"--plan|--title|{title}|":
            faults.append(f"the preview step calls the script with {after['calls']!r}")
        if warns and re.search(r"^::error", out, re.M):
            faults.append(f"the preview step shows an error on a check that passes, when {label}")
    rc, out, _ = execute(script, {"TITLE": title}, {})
    if rc != 0 or "::warning::" not in out:
        faults.append(f"the preview step exits {rc} when the script is missing, and prints {out!r}")
    return faults

@functools.lru_cache(maxsize=None)
def names_faults(script):
    names, path = "alpha\n# a comment\nbeta", ".claude/private-names.txt"  # where test_private_names.sh looks
    rc, _, after = execute(script, {"PRIVATE_NAMES": names}, {})
    if (rc, after.get(path)) != (0, names + "\n"):
        return [f"the private-name step exits {rc} and leaves {after.get(path)!r} in {path}"]
    return []

def contracts(root):
    """Run every contract against the tree at `root`; return the list of faults. Most are a way for
    `CI gate` to pass when a check failed, was skipped, never ran, or looked at the wrong code."""
    faults = []
    fail = faults.append
    path = root / ".github" / "workflows" / "ci.yml"
    if not path.exists():
        return ["ci.yml is missing"]
    wf = load(path)
    jobs = wf.get("jobs") or {}
    missing = {*CI_FEEDERS, "gate"} - set(jobs)
    if missing:
        return [f"ci.yml has no job {sorted(missing)}"]

    # --- the workflow ---
    if wf.get("name") != "CI":
        fail(f"ci.yml name must be CI — got {wf.get('name')}")
    if triggers(wf) != CI_TRIGGERS:
        fail(f"ci.yml triggers must be exactly {CI_TRIGGERS} — got {triggers(wf)}")
    if wf.get("permissions") != {"contents": "read"}:
        fail(f"ci.yml permissions must be exactly contents: read — got {wf.get('permissions')}")
    if wf.get("concurrency") != CI_CONCURRENCY:
        fail(f"ci.yml concurrency must be exactly {CI_CONCURRENCY} — got {wf.get('concurrency')}")
    banned = CI_BANNED_KEYS & set(keys(wf))
    if banned:
        fail(f"ci.yml must not use {sorted(banned)}: a failed command must always fail its job")

    # --- every job: bounded, and never skipped ---
    for job_id, job in jobs.items():
        if type(job.get("timeout-minutes")) is not int:
            fail(f"ci.yml:{job_id} has no timeout-minutes")
        if "permissions" in job:
            fail(f"ci.yml:{job_id} must not set its own permissions (they replace the workflow's)")
        if job_id != "gate" and "if" in job:
            fail(f"ci.yml:{job_id} must have no job-level if: (only the gate has one)")

    # --- every job but the gate looks at the commit under test, and drops the token it fetched it with ---
    for job_id, want in CI_CHECKOUTS.items():
        found = [(i, s.get("with")) for i, s in enumerate(jobs[job_id]["steps"])
                 if str(s.get("uses", "")).startswith("actions/checkout@")]
        if found != [(0, want)]:
            fail(f"ci.yml:{job_id} must check out once, in its first step, with exactly {want} — got {found}")

    # --- every command is a step of its own, spelled exactly ---
    if set(GUARDS) != EXPECTED_GUARDS:
        fail(f"GUARDS and EXPECTED_GUARDS differ: {sorted(set(GUARDS) ^ EXPECTED_GUARDS)}")
    for job_id, want in CI_COMMANDS:
        found = sum(command(s) == want for s in jobs[job_id]["steps"])
        if found != 1:
            fail(f"ci.yml:{job_id} must have exactly one step that runs `{want}` and nothing else — found {found}")

    # --- no step is skipped: a skipped step leaves its job green ---
    for job_id in [j for j in jobs if j != "checks"]:  # checks is held to a rule of its own, below
        for step in jobs[job_id]["steps"]:
            want = "steps.scope.outputs.run != 'false'" if command(step) == SLOW_BELTS else None
            if condition(step) != want:
                fail(f"ci.yml:{job_id} step-level if: must be {want} on `{command(step) or step.get('uses')}` — got {condition(step)}")

    # --- checks: one failing step does not hide the others ---
    first, *rest = jobs["checks"]["steps"]
    if "if" in first:
        fail("ci.yml:checks step-level if: must be None on the checkout")
    strict = [s for s in rest if "claude plugin validate" in command(s)]
    shellcheck = [s for s in rest if str(s.get("uses", "")).startswith("ludeeus/action-shellcheck@")]
    always = strict + shellcheck + [s for s in rest if command(s) in {c for _, c in CI_COMMANDS}]
    for step in rest:
        label = step.get("name") or command(step) or step.get("uses")
        if ANYWAY not in (condition(step) or ""):
            fail(f"ci.yml:checks step `{label}` needs an if: with {ANYWAY}, so it runs after a failed step")
        elif step in always and condition(step) != ANYWAY:
            fail(f"ci.yml:checks step `{label}` must run every time: its if: must be exactly {ANYWAY} — got {condition(step)}")
    if len(shellcheck) != 1:
        fail(f"ci.yml:checks must run ShellCheck in exactly one step — found {len(shellcheck)}")
    for step in shellcheck:
        if step.get("with") != SHELLCHECK_WITH:
            fail(f"ci.yml:checks must run ShellCheck with exactly {SHELLCHECK_WITH} — got {step.get('with')}")
    if len(strict) != 1:
        fail(f"ci.yml:checks must run `claude plugin validate` in exactly one step — found {len(strict)}")
    for step in strict:
        for why in strict_faults(step["run"]):
            fail(f"ci.yml:checks: {why}")

    # --- checks: a PR to main shows what its merge publishes, and that never decides the result ---
    preview = [s for s in rest if f"{PUBLISH} --plan" in command(s)]
    if len(preview) != 1:
        fail(f"ci.yml:checks must run `{PUBLISH} --plan` in exactly one step — found {len(preview)}")
    for step in preview:
        if condition(step) != f"{ANYWAY} && github.base_ref == 'main'":
            fail(f"ci.yml:checks must preview the release on a PR to main only, also after a failed step — got {condition(step)}")
        if step.get("env") != PREVIEW_ENV:
            fail(f"ci.yml:checks must give the preview exactly {PREVIEW_ENV} — got {step.get('env')}")
        for why in preview_faults(command(step)):
            fail(f"ci.yml:checks: {why}")

    # --- tests: the private-name list reaches one step and nothing else, and that step writes it down ---
    secret = "secrets.private_names"  # lower case, because GitHub ignores the case of the name
    if str(wf).lower().count(secret) != 1 or secret not in str(jobs["tests"]["steps"]).lower():
        fail("ci.yml must read secrets.PRIVATE_NAMES in exactly one step, in tests")
    else:
        step = next(s for s in jobs["tests"]["steps"] if secret in str(s).lower())
        if step.get("env") != {"PRIVATE_NAMES": "${{ secrets.PRIVATE_NAMES }}"}:
            fail(f"ci.yml:tests must pass the list as PRIVATE_NAMES, the name its script reads — got {step.get('env')}")
        for why in names_faults(command(step)):
            fail(f"ci.yml:tests: {why}")
        # Without the list its guard skips and still passes, so the list has to be there first.
        belts = [i for i, s in enumerate(jobs["tests"]["steps"]) if command(s) == FAST_BELTS]
        if belts and belts[0] < jobs["tests"]["steps"].index(step):
            fail("ci.yml:tests must load the private-name list before it runs the belts")

    # --- docs-tests: the decision to run the slow belts can fail, and is never read as a `false` ---
    scope = [s for s in jobs["docs-tests"]["steps"] if s.get("id") == "scope"]
    if len(scope) != 1:
        fail(f"ci.yml:docs-tests must have exactly one step with id: scope — found {len(scope)}")
    for step in scope:
        for why in scope_faults(command(step)):
            fail(f"ci.yml:docs-tests: {why}")

    # --- the gate: waits for every other job, always runs, passes only when all of them succeeded ---
    gate = jobs["gate"]
    needs = gate.get("needs") or []
    if set([needs] if isinstance(needs, str) else needs) != set(jobs) - {"gate"}:
        fail(f"ci.yml:gate needs must name every other job, {sorted(set(jobs) - {'gate'})} — got {needs}")
    if condition(gate) != "always()":
        fail(f"ci.yml:gate if: must be exactly always() (a skipped required check counts as passed) — got {condition(gate)}")
    if gate.get("name") != CI_GATE_NAME:
        fail(f"ci.yml:gate name must be exactly {CI_GATE_NAME} — got {gate.get('name')}")
    if len(gate["steps"]) != 1 or gate["steps"][0].get("env") != {"NEEDS": "${{ toJSON(needs) }}"}:
        fail("ci.yml:gate must have exactly one step, with only NEEDS: ${{ toJSON(needs) }} in its env")
    for why in gate_faults(command(gate["steps"][0])):
        fail(f"ci.yml:gate: {why}")
    return faults

# Each mutant breaks ci.yml by editing it: old text, new text, label, the message it must be rejected with.
# STEP is a step's name line and JOB a job's, to add a key under it. ANYWAY_LINE is the `if:` in checks.
CI_YML = root / ".github" / "workflows" / "ci.yml"
CI_TEXT = CI_YML.read_text() if CI_YML.exists() else ""
MUTANTS = []
STEP = "      - name: {}\n"
ANYWAY_LINE = "        if: ${{ !cancelled() }}\n"
JOB = "    name: {}\n"

def ci(old, new, label, message):
    MUTANTS.append(("ci.yml", old, new, label, message))

def ci_add(after, line, label, message):
    ci(after, after + line, label, message)

# the workflow
ci("name: CI\n", "name: Plugin Validation\n", "renamed", "name must be CI")
ci("types: [opened, synchronize, reopened]", "types: [opened, synchronize]", "ignores a reopened PR", "triggers must be")
ci("  push:\n", "  push:\n    paths: ['**.sh']\n", "skips a push by path", "triggers must be")
ci("contents: read", "contents: write", "can write contents", "permissions must be exactly")
ci_add(JOB.format("Checks"), "    permissions: write-all\n", "a job sets its own permissions", "checks must not set its own permissions")
ci("github.run_id }}", "github.ref }}", "groups pushes by branch, so a waiting run is cancelled", "concurrency must be")
ci("cancel-in-progress: ${{ github.event_name == 'pull_request' }}", "cancel-in-progress: true", "cancels running pushes", "concurrency must be")
ci_add("\njobs:\n", "  extra:\n    runs-on: ubuntu-latest\n    steps: []\n", "a job without a timeout", "extra has no timeout-minutes")
ci_add(STEP.format("Validate plugin manifests"), "        continue-on-error: true\n", "a step may fail", "must not use ['continue-on-error']")
ci_add(JOB.format("Tests"), "    continue-on-error: true\n", "a job may fail", "must not use ['continue-on-error']")
ci("\njobs:\n", "\ndefaults:\n  run:\n    shell: bash {0}\n\njobs:\n", "scripts run without -e", "must not use ['defaults', 'shell']")
for title, job_id in (("Checks", "checks"), ("Docs settled", "docs-settled")):
    ci_add(JOB.format(title), "    if: github.base_ref == 'main'\n", f"{job_id} is skipped on some runs", f"{job_id} must have no job-level if:")
ci("  docs-settled:\n", "  docs-done:\n", "a job is gone under its name", "has no job ['docs-settled']")

# the gate
ci("needs: [checks, tests, docs-tests, docs-settled]", "needs: [checks, tests, docs-tests]", "the gate ignores docs-settled", "gate needs must name every other job")
ci_add("\njobs:\n", "  extra:\n    runs-on: ubuntu-latest\n    timeout-minutes: 5\n    steps: []\n", "a job the gate does not wait for", "gate needs must name every other job")
ci("    if: always()\n", "", "the gate is skipped when a job fails", "gate if: must be exactly always()")
ci("    if: always()\n", "    if: always() && github.event_name == 'push'\n", "the gate is skipped on a PR", "gate if: must be exactly always()")
ci("'CI gate (push)'", "'CI gate'", "a push run can satisfy the required check", "gate name must be exactly")
ci("${{ toJSON(needs) }}", "${{ toJSON(needs.checks) }}", "the gate reads one job", "gate must have exactly one step")
ci('== "success"', '!= "failure"', "the gate accepts cancelled and skipped", "the gate step exits 0 when checks reports skipped")
ci("length > 0 and ", "", "the gate accepts no jobs", "the gate step exits 0 when there are no jobs")
ci("jq -e 'length", "jq 'length", "the gate ignores its own answer", "the gate step exits 0 when checks reports failure")

# checks
ci("run: .github/scripts/check-sibling-probes.sh\n", "run: echo skipped\n", "checks drops a guard", "step that runs `.github/scripts/check-sibling-probes.sh`")
ci("run: .github/scripts/check-references.sh\n", "run: .github/scripts/check-references.sh || true\n", "a guard's failure is ignored", "step that runs `.github/scripts/check-references.sh`")
for name in ("Run ShellCheck on all .sh files", "Check reference file integrity", "Install the Claude Code CLI", "Validate every plugin with --strict"):
    ci(STEP.format(name) + ANYWAY_LINE, STEP.format(name), f"`{name}` stops after a failed step", f"step `{name}` needs an if:")
for name in ("Run ShellCheck on all .sh files", "Check reference file integrity", "Validate every plugin with --strict"):
    ci(STEP.format(name) + ANYWAY_LINE, STEP.format(name) + "        if: ${{ !cancelled() && github.base_ref == 'main' }}\n",
       f"`{name}` is skipped on some runs", f"step `{name}` must run every time")
ci("uses: ludeeus/action-shellcheck@", "uses: ludeeus/action-other@", "checks drops ShellCheck", "must run ShellCheck in exactly one step")
ci(STEP.format("Run ShellCheck on all .sh files"), ANYWAY_LINE + STEP.format("Run ShellCheck on all .sh files"),
   "the checkout has a condition", "checks step-level if: must be None on the checkout")
ci("          persist-credentials: false\n", "          persist-credentials: false\n          ref: main\n", "checks looks at main, not at the change",
   "checks must check out once, in its first step, with exactly {'persist-credentials': False}")
ci("severity: warning", "severity: error", "ShellCheck reports errors only", "must run ShellCheck with exactly")
ci("claude-code@2.1.314", "claude-code@latest", "the CLI version floats", "step that runs `npm install --global @anthropic-ai/claude-code@2.1.314`")
ci('            echo "::group::claude plugin validate $src --strict"\n            claude plugin validate "$src" --strict || status=1\n', "",
   "checks drops the strict validation", "must run `claude plugin validate` in exactly one step")
ci('|| status=1', '|| true', "the strict loop ignores a failure", "the strict step exits 0 when the first plugin fails")
ci('claude plugin validate "$src" --strict || status=1', 'status=0; claude plugin validate "$src" --strict || status=1',
   "the strict loop forgets an earlier failure", "the strict step exits 0 when the first plugin fails")
ci('if [ -z "$sources" ]; then', 'if false; then', "the strict loop accepts an empty marketplace", "the strict step exits 0 when the marketplace lists no plugins")
ci('            echo "::error::cannot read the plugin list from .claude-plugin/marketplace.json"\n            exit 1\n',
   '            echo "::error::cannot read the plugin list from .claude-plugin/marketplace.json"\n            exit 0\n',
   "the strict loop accepts an unreadable marketplace", "the strict step exits 0 when the marketplace is not JSON")
ci("::error::cannot read", "cannot read", "an unreadable marketplace has no annotation", "prints no ::error:: when the marketplace is not JSON")
ci('"$src" --strict ||', '"$src" ||', "the strict loop is not strict", "the strict step checks the wrong plugins when every plugin is valid")
ci("publish-release.sh --check\n", "publish-release.sh --check || true\n", "a version without a changelog is ignored", "step that runs `.github/scripts/publish-release.sh --check`")
ci("${{ !cancelled() && github.base_ref == 'main' }}", "${{ !cancelled() }}", "every PR previews a release", "must preview the release on a PR to main only")
ci("          TITLE: ${{ github.event.pull_request.title }}\n", "", "the preview doesn't get the PR's title", "must give the preview exactly")
ci('2>&1)" || status=$?', '2>&1)"', "a failed preview fails the job", "the preview step exits 1 when the plan fails")
ci("(create|release-only|latest)\\ ", "", "any line of the preview becomes a notice", "the preview step exits 0 when the plan has odd lines")
ci("${plan//::error::/::warning::}", "$plan", "a failed preview shows an error", "shows an error on a check that passes")

# tests
ci("run-all.sh --skip-slow", "run-all.sh --list", "tests runs no belt", "step that runs `bash tests/run-all.sh --skip-slow`")
ci_add(STEP.format("Load the private-name list"), "        if: github.event_name == 'push'\n", "the private-name list is not loaded on a PR", "tests step-level if: must be None")
ci_add(STEP.format("Install belt dependencies"), "        env:\n          NAMES: ${{ secrets.private_names }}\n", "a second step reads the private names", "in exactly one step, in tests")
ci("pip install jsonschema pyyaml", "pip install pyyaml", "the schema belts have no jsonschema", "step that runs `pip install jsonschema pyyaml`")
ci("          PRIVATE_NAMES: ${{", "          NAMES: ${{", "the list reaches the step under another name", "tests must pass the list as PRIVATE_NAMES")
load_names = re.search(re.escape(STEP.format("Load the private-name list")) + r".*?(?=      - name: )", CI_TEXT, re.S)
load_names = load_names.group() if load_names else STEP.format("Load the private-name list")
run_belts = STEP.format("Run every belt except the slow ones") + f"        run: {FAST_BELTS}\n"
ci(load_names + run_belts, run_belts + load_names, "the belts run before the private-name list is there", "must load the private-name list before it runs the belts")
ci('if [ -z "$PRIVATE_NAMES" ]; then', 'if [ -n "$PRIVATE_NAMES" ]; then', "the private-name list is never written", "leaves None in .claude/private-names.txt")

# docs-tests
ci("fetch-depth: 2", "fetch-depth: 1", "docs-tests has no base to compare with", "docs-tests must check out once")
ci("          fetch-depth: 2\n          persist-credentials: false\n", "          fetch-depth: 2\n", "docs-tests keeps a token", "docs-tests must check out once")
ci("steps.scope.outputs.run != 'false'", "steps.scope.outputs.run == 'true'", "an odd answer skips the slow belts", "docs-tests step-level if: must be")
ci("id: scope", "id: changed", "the slow belts read a step that isn't there", "exactly one step with id: scope")
ci("run-all.sh --only-slow", "run-all.sh --only-slow --list", "docs-tests runs no belt", "step that runs `bash tests/run-all.sh --only-slow`")
ci("docs-tooling-changed.sh HEAD^1)\"", "docs-tooling-changed.sh HEAD^1)\" || true", "a crash is read as an answer", "the scope step passes when the script crashes")
ci("docs-tooling-changed.sh HEAD^1)", "docs-tooling-changed.sh HEAD^2)", "compares with the PR's own head", "the scope step on a PR that changes the docs tooling")
ci('[ "$GITHUB_EVENT_NAME" = push ]', '[ "$GITHUB_EVENT_NAME" != push ]', "never runs the slow belts on a PR", "the scope step on a PR that changes the docs tooling")

# docs-settled
ci("fetch-depth: 0", "fetch-depth: 1", "docs-settled cannot see origin/main", "docs-settled must check out once")
ci("origin/main..HEAD --gate", "origin/main..HEAD", "docs-settled does not gate", "step that runs `bash .claude/skills/release-docs/scripts/docs-detect.sh")
ci("origin/main..HEAD --gate", "HEAD~1..HEAD --gate", "docs-settled checks only the last commit", "step that runs `bash .claude/skills/release-docs/scripts/docs-detect.sh")
ci_add(STEP.format("Fail while the docs owe anything"), "        if: github.base_ref == 'main'\n", "the docs gate is skipped on a feature PR", "docs-settled step-level if: must be None")

check("ci.yml contracts", root, contracts, MUTANTS)
PY
