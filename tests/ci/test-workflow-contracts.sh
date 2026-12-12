#!/usr/bin/env bash
# test-workflow-contracts.sh — contracts for workflow behaviour CI cannot exercise on a PR.
#
# For ci.yml: its shape, that the gate needs every other job, that no check can be skipped or
# ignored, and what three of its steps do when their `run` text is executed (the gate, the docs-tooling
# decision, the strict loop). For the rest: claude-code-action v1 inputs, the completion guard, the
# review workflows' triggers, token, permissions and fork/bot gates, the audit's no-push shape, the set
# of secrets any workflow may read, event values in `run:` text, and the Dependabot config.
# Requires bash, jq, and python3 with PyYAML.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

python3 - "$ROOT" <<'PY'
import functools, json, pathlib, re, shutil, subprocess, sys, tempfile
import yaml

root = pathlib.Path(sys.argv[1])
failures = []

def fail(msg):
    failures.append(msg)

def load(path):
    return yaml.safe_load(path.read_text())

CCA = "anthropics/claude-code-action@"
GUARD = ".github/scripts/assert-claude-run-complete.sh"
BETA_ONLY = {"direct_prompt", "model", "max_turns", "timeout_minutes", "mode",
             "custom_instructions", "override_prompt", "anthropic_model",
             "fallback_model", "allowed_tools", "disallowed_tools"}
SAME_REPO = "github.event.pull_request.head.repo.full_name == github.repository"
NOT_BOT_ACTOR = "!endsWith(github.actor, '[bot]')"
# `synchronize` is the event for a push to an open PR: without it, nothing replaces an older review.
REVIEW_TRIGGERS = {"pull_request": {"types": ["opened", "synchronize"], "branches": ["main", "develop"]}}
REVIEW_TOKEN = "${{ secrets.GITHUB_TOKEN }}"
REVIEW_PERMISSIONS = {"contents": "read", "pull-requests": "write", "issues": "write", "actions": "read"}
# Anyone can fire these, by commenting or by opening a PR from a fork, and the run can hold secrets
# and a write token.
FORBIDDEN_TRIGGERS = {"issue_comment", "pull_request_review_comment", "pull_request_target"}

# Every gated job's `if:` must EQUAL this expression (whitespace-normalised). Substring checks let a
# gate survive while the logic around it breaks (&& -> ||, a `!` prefix); exact match does not. A
# deliberate condition change must update this table — that is the point.
PR_REVIEW_IF = ("github.event_name == 'pull_request' && "
                "github.event.pull_request.head.repo.full_name == github.repository && "
                "!endsWith(github.actor, '[bot]')")
EXPECTED_IF = {
    ("claude.yml", "pr-review"): PR_REVIEW_IF,
    ("security-review.yml", "auto-security-review"): PR_REVIEW_IF,
}

# The only secrets a workflow may read. A new one is a decision for the owner, so it fails here.
ALLOWED_SECRETS = {"GITHUB_TOKEN", "CLAUDE_CODE_OAUTH_TOKEN", "PRIVATE_NAMES"}
# GitHub reads context names without regard to case, so both patterns ignore it.
SECRET_RE = re.compile(r"secrets\.([A-Za-z_][A-Za-z0-9_]*)", re.I)
EXPR_RE = re.compile(r"\$\{\{(.*?)\}\}", re.S)
# `secrets` in an expression that is not followed by `.NAME`: `secrets['X']`, `toJSON(secrets)`.
BARE_SECRETS_RE = re.compile(r"\bsecrets\b(?!\.[A-Za-z_])", re.I)

def secrets_context_misuse(wf_path):
    """Uses of the `secrets` context that the name check cannot see. The word in a comment or in
    prompt text is not a use: only `${{ }}` expressions, `if:` values and `secrets:` keys count."""
    wf = load(wf_path)
    exprs = EXPR_RE.findall(wf_path.read_text())
    bad = []
    for job_id, job in (wf.get("jobs") or {}).items():
        if "secrets" in job:
            bad.append(f"{job_id} sets `secrets:` (inherit passes every secret to a called workflow)")
        exprs.append(str(job.get("if", "")))
        exprs.extend(str(s.get("if", "")) for s in job.get("steps", []) or [])
    bad.extend(f"expression `{e.strip()}` uses the secrets context other than as secrets.NAME"
               for e in exprs if BARE_SECRETS_RE.search(e))
    return bad

# Workflows whose claude-code-action use is under contract.
CONTRACT_FILES = ["claude.yml", "security-review.yml", "tooling-gap-audit.yml"]

def triggers(wf):
    """Return the workflow's `on:` as a dict. YAML 1.1 reads the bare key `on` as True."""
    on = wf.get("on", wf.get(True)) or {}
    if isinstance(on, str):
        on = [on]
    return on if isinstance(on, dict) else dict.fromkeys(on)

def cca_steps(job):
    return [s for s in job.get("steps", []) if str(s.get("uses", "")).startswith(CCA)]

def guarded(job):
    steps = job.get("steps", [])
    for i, step in enumerate(steps):
        if step.get("id") == "claude" and str(step.get("uses", "")).startswith(CCA):
            for later in steps[i + 1:]:
                env = later.get("env", {}) or {}
                if (GUARD in str(later.get("run", ""))
                        and str(later.get("if", "")).strip() == "always()"
                        and "steps.claude.outputs.conclusion" in str(env.get("CLAUDE_CONCLUSION", ""))
                        and "steps.claude.outputs.execution_file" in str(env.get("CLAUDE_EXECUTION_FILE", ""))):
                    return True
    return False

def claude_args(step):
    return str((step.get("with") or {}).get("claude_args", ""))

# An event value in a `run:` is pasted into the script before bash reads it, so a PR title or branch
# name could run as code. This matches any use of the `github` context except a plain field other than
# `event` and `head_ref`.
EVENT_IN_RUN_RE = re.compile(r"\bgithub\b(?!\.(?!event\b|head_ref\b)\w)", re.I)

# --- ci.yml: the one required check, `CI gate` ---
CI_FEEDERS = ["checks", "tests", "docs-tests", "docs-settled"]  # the jobs the gate waits for
CI_TRIGGERS = {"push": {"branches": ["main", "develop"]},
               "pull_request": {"types": ["opened", "synchronize", "reopened"], "branches": ["main", "develop"]}}
# Pushes are grouped by run id, not by branch. GitHub keeps one pending run per group and cancels an
# older pending one even when cancel-in-progress is false, so two quick pushes would lose a run.
CI_CONCURRENCY = {"group": "ci-${{ github.event.pull_request.number || github.run_id }}",
                  "cancel-in-progress": "${{ github.event_name == 'pull_request' }}"}
CI_GATE_NAME = "${{ github.event_name == 'pull_request' && 'CI gate' || 'CI gate (push)' }}"
GUARDS = ["validate-manifests.sh", "check-structure.sh", "check-version-sync.sh", "check-references.sh",
          "run-ref-guards.sh", "check-sibling-probes.sh", "check-action-pinning.sh", "check-state-gitignore.sh"]
ANYWAY = "!cancelled()"
SLOW_BELTS = "bash tests/run-all.sh --only-slow"
# Commands that must be the whole `run` of exactly one step: an added `|| true` is not the same command.
CI_COMMANDS = [("checks", f".github/scripts/{g}") for g in GUARDS] + [
    ("tests", "bash tests/run-all.sh --skip-slow"),
    ("docs-tests", SLOW_BELTS),
    ("docs-settled", "bash .claude/skills/release-docs/scripts/docs-detect.sh --range origin/main..HEAD --gate"),
]
# Keys that would let a step fail without failing its job, or run it in another shell than `bash -e`,
# which is what the executed steps below are tested with.
CI_BANNED_KEYS = {"continue-on-error", "shell", "defaults"}

def keys(node):
    """Every mapping key anywhere in a parsed YAML node."""
    if isinstance(node, dict):
        for k, v in node.items():
            yield k
            yield from keys(v)
    elif isinstance(node, list):
        for v in node:
            yield from keys(v)

def condition(node):
    """The `if:` of a job or step without its ${{ }} wrapper, or None when it has none."""
    if "if" not in node:
        return None
    text = " ".join(str(node["if"]).split())
    wrapped = re.fullmatch(r"\$\{\{(.*)\}\}", text)
    return wrapped.group(1).strip() if wrapped else text

def command(step):
    return str(step.get("run", "")).strip()

def execute(script, env, files):
    """Run a step's `run` text as a runner does (`bash -e <file>`), in a scratch folder that holds
    `files`. The PATH is the folder's own bin/: jq, and any stub `files` puts there. Return the exit
    code, the output, what the step wrote to $GITHUB_OUTPUT, and what the stubs wrote to $CALLS."""
    with tempfile.TemporaryDirectory() as tmp:
        t = pathlib.Path(tmp)
        for name, text in {"step.sh": script, "output": "", "calls": "", **files}.items():
            (t / name).parent.mkdir(parents=True, exist_ok=True)
            (t / name).write_text(text)
            (t / name).chmod(0o755)
        (t / "bin").mkdir(exist_ok=True)
        (t / "bin" / "jq").symlink_to(shutil.which("jq"))
        env = {"PATH": str(t / "bin"), "GITHUB_OUTPUT": str(t / "output"), "CALLS": str(t / "calls"), **env}
        ran = subprocess.run([shutil.which("bash"), "-e", str(t / "step.sh")], cwd=t, env=env, text=True,
                             stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
        return ran.returncode, ran.stdout, (t / "output").read_text(), (t / "calls").read_text()

# The three functions below return what a step gets wrong, as a list. Their answer depends only on the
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
        rc, out, _, _ = execute(script, {"NEEDS": needs}, {})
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
        rc, _, output, called = execute(script, {"GITHUB_EVENT_NAME": event}, files)
        if (rc, output, called) != (0, want, calls):
            faults.append(f"the scope step {label} exits {rc}, writes {output!r} and calls the script with {called!r}")
    for label, files in (("the script crashes after printing false", stub("echo false; exit 1")),
                         ("the script is missing", {})):
        rc, _, output, _ = execute(script, {"GITHUB_EVENT_NAME": "pull_request"}, files)
        if rc == 0:
            faults.append(f"the scope step passes when {label} (it writes {output!r})")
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
        rc, out, _, called = execute(script, {}, files)
        if (rc == 0) != passes:
            faults.append(f"the strict step exits {rc} when {label}")
        if error and "::error::" not in out:
            faults.append(f"the strict step prints no ::error:: when {label}")
        if called != "".join(f"plugin validate ./{n} --strict\n" for n in checked):
            faults.append(f"the strict step checks the wrong plugins when {label}: {called!r}")
    return faults

def ci_contracts(wf_dir):
    """The contracts for ci.yml. Every fault here is a way for `CI gate` to pass with a check that
    failed, was skipped or never ran, or for the gate to lose the name branch protection asks for."""
    if not (wf_dir / "ci.yml").exists():
        fail("ci.yml is missing")
        return
    wf = load(wf_dir / "ci.yml")
    jobs = wf.get("jobs") or {}
    missing = {*CI_FEEDERS, "gate"} - set(jobs)
    if missing:
        fail(f"ci.yml has no job {sorted(missing)}")
        return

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

    # --- every command is a step of its own, spelled exactly ---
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
    if "if" in first or not str(first.get("uses", "")).startswith("actions/checkout@"):
        fail("ci.yml:checks must start with an unconditional checkout")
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
    if len(strict) != 1:
        fail(f"ci.yml:checks must run `claude plugin validate` in exactly one step — found {len(strict)}")
    for step in strict:
        for why in strict_faults(step["run"]):
            fail(f"ci.yml:checks: {why}")

    # --- tests: the private-name list reaches one step and nothing else ---
    secret = "secrets.private_names"  # lower case, because GitHub ignores the case of the name
    if str(wf).lower().count(secret) != 1 or secret not in str(jobs["tests"]["steps"]).lower():
        fail("ci.yml must read secrets.PRIVATE_NAMES in exactly one step, in tests")

    # --- docs-tests and docs-settled: enough history to compare, and a decision that can fail ---
    for job_id, depth in (("docs-tests", 2), ("docs-settled", 0)):
        checkout = jobs[job_id]["steps"][0]
        if not str(checkout.get("uses", "")).startswith("actions/checkout@") or (checkout.get("with") or {}).get("fetch-depth") != depth:
            fail(f"ci.yml:{job_id} must start with a checkout at fetch-depth: {depth}")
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

def run_contracts(root):
    """Run every contract against the tree at `root`; return the list of failures."""
    global failures
    failures = []
    wf_dir = root / ".github" / "workflows"

    # --- every contracted claude-code-action use: v1 inputs only, job has a timeout ---
    for name in CONTRACT_FILES:
        wf = load(wf_dir / name)
        for job_id, job in wf["jobs"].items():
            steps = cca_steps(job)
            for step in steps:
                stale = BETA_ONLY & set((step.get("with") or {}).keys())
                if stale:
                    fail(f"{name}:{job_id} passes beta-only inputs v1 silently ignores: {sorted(stale)}")
            if steps and "timeout-minutes" not in job:
                fail(f"{name}:{job_id} runs claude-code-action without a job timeout-minutes (v1 dropped timeout_minutes)")

    # --- gate logic: every gated job's condition is exactly the expected expression ---
    for (wf_name, job_id), want in EXPECTED_IF.items():
        job = load(wf_dir / wf_name)["jobs"][job_id]
        got = " ".join(str(job.get("if", "")).split())
        if got != want:
            fail(f"{wf_name}:{job_id} if: is not the expected gate expression\n      want: {want}\n      got:  {got}")

    ci_contracts(wf_dir)

    # --- every workflow: no forbidden trigger, no event value in a script, no PR checked out by number ---
    # `gh pr checkout` can fetch any PR, a fork's included. The fork gate covers only the PR that
    # started the run, so later steps would run that code with secrets in scope.
    for wf_path in sorted(wf_dir.glob("*.y*ml")):
        wf = load(wf_path)
        banned = FORBIDDEN_TRIGGERS & set(triggers(wf))
        if banned:
            fail(f"{wf_path.name} must not be triggered by {sorted(banned)}")
        for job_id, job in (wf.get("jobs") or {}).items():
            for step in job.get("steps", []) or []:
                for expr in EXPR_RE.findall(str(step.get("run", ""))):
                    if EVENT_IN_RUN_RE.search(expr):
                        fail(f"{wf_path.name}:{job_id} puts `${{{{{expr}}}}}` in a run: script; pass it through env:")
                if "gh pr checkout" in str(step.get("run", "")):
                    fail(f"{wf_path.name}:{job_id} runs `gh pr checkout`: later steps would run that PR's code with secrets in scope")

    # --- secrets: names are read from the raw text, so a secrets.NAME anywhere in the file counts;
    # any other use of the context (an index, toJSON, `secrets: inherit`) fails ---
    for wf_path in sorted(wf_dir.glob("*.y*ml")):
        for why in secrets_context_misuse(wf_path):
            fail(f"{wf_path.name}: {why}")
        for name in sorted({n.upper() for n in SECRET_RE.findall(wf_path.read_text())} - ALLOWED_SECRETS):
            fail(f"{wf_path.name} reads secrets.{name}; only {sorted(ALLOWED_SECRETS)} may be read")

    # --- automatic PR reviews: one job on pull_request, GitHub's token, least permissions, a newer
    # push cancels the older review, tag mode, guard, fork + bot gates ---
    for wf_name, job_id, turns, group in (
            ("claude.yml", "pr-review", "--max-turns 40",
             "claude-review-${{ github.event.pull_request.number }}"),
            ("security-review.yml", "auto-security-review", "--max-turns 100",
             "security-review-${{ github.event.pull_request.number }}")):
        wf = load(wf_dir / wf_name)
        if triggers(wf) != REVIEW_TRIGGERS:
            fail(f"{wf_name} triggers must be exactly {REVIEW_TRIGGERS} — got {triggers(wf)}")
        if wf.get("permissions") != REVIEW_PERMISSIONS:
            fail(f"{wf_name} permissions must be exactly {REVIEW_PERMISSIONS} — got {wf.get('permissions')}")
        concurrency = wf.get("concurrency")
        if not isinstance(concurrency, dict):
            concurrency = {}
        if concurrency.get("group") != group:
            fail(f"{wf_name} concurrency.group must be exactly {group} (a shared group would make the two reviews cancel each other) — got {concurrency.get('group')}")
        if concurrency.get("cancel-in-progress") is not True:
            fail(f"{wf_name} must set concurrency cancel-in-progress: true (a newer push replaces the older review)")
        if len(wf["jobs"]) != 1:
            fail(f"{wf_name} must have exactly one job — found {sorted(wf['jobs'])}")
        job = wf["jobs"][job_id]
        if "permissions" in job:
            fail(f"{wf_name}:{job_id} must not set its own permissions (they replace the workflow's)")
        cond = str(job.get("if", ""))
        for needle in ("github.event_name == 'pull_request'", SAME_REPO, NOT_BOT_ACTOR):
            if needle not in cond:
                fail(f"{wf_name}:{job_id} if: is missing `{needle}`")
        if not guarded(job):
            fail(f"{wf_name}:{job_id} has no completion guard after its claude step")
        step = cca_steps(job)[0]
        if (step.get("with") or {}).get("github_token") != REVIEW_TOKEN:
            fail(f"{wf_name}:{job_id} must pass github_token: {REVIEW_TOKEN} (skips the App-token exchange, which refuses a PR that edits this file)")
        if (step.get("with") or {}).get("track_progress") is not True:
            fail(f"{wf_name}:{job_id} must set track_progress: true (tag mode keeps one tracking comment)")
        if turns not in claude_args(step):
            fail(f"{wf_name}:{job_id} claude_args must contain `{turns}`")
        if "PR NUMBER:" not in str((step.get("with") or {}).get("prompt", "")):
            fail(f"{wf_name}:{job_id} prompt must name the PR NUMBER")

    # --- tooling-gap audit: one guarded agent-mode pass, report filed as an issue, never pushes ---
    audit_wf = load(wf_dir / "tooling-gap-audit.yml")
    audit_on = triggers(audit_wf)
    audit = audit_wf["jobs"]["audit"]
    if "schedule" not in audit_on:
        fail("tooling-gap-audit.yml must keep its schedule trigger")
    if "ref" not in ((audit_on.get("workflow_dispatch") or {}).get("inputs") or {}):
        fail("tooling-gap-audit.yml workflow_dispatch must accept a `ref` input (branch verification runs)")
    if audit_wf.get("permissions") != {"contents": "read", "issues": "write"}:
        fail(f"tooling-gap-audit.yml permissions must be exactly contents: read, issues: write — got {audit_wf.get('permissions')}")
    audit_cca = cca_steps(audit)
    if len(audit_cca) != 1:
        fail(f"tooling-gap-audit.yml must run exactly one Claude step (two steps overwrite one execution file) — found {len(audit_cca)}")
    elif "github_token" not in (audit_cca[0].get("with") or {}):
        fail("tooling-gap-audit.yml Claude step must pass github_token (skips the App-token exchange that rejects branch runs)")
    if not guarded(audit):
        fail("tooling-gap-audit.yml has no completion guard after its claude step")
    runs = "\n".join(str(s.get("run", "")) for s in audit.get("steps", []))
    if "git push" in runs or "git commit" in runs:
        fail("tooling-gap-audit.yml must not commit or push — the report lives in an issue")
    for needle in (".github/scripts/audit-tooling.sh", ".github/scripts/collect-audit-findings.sh",
                   ".github/scripts/open-gap-audit-issue.sh"):
        if needle not in runs:
            fail(f"tooling-gap-audit.yml must run {needle}")

    # --- Dependabot: monthly, grouped, into develop ---
    dep_path = root / ".github" / "dependabot.yml"
    if not dep_path.exists():
        fail(".github/dependabot.yml is missing — SHA pins would go stale silently")
    else:
        dep = load(dep_path)
        ups = [u for u in dep.get("updates", []) if u.get("package-ecosystem") == "github-actions"]
        if len(ups) != 1:
            fail(f"dependabot.yml needs exactly one github-actions entry, found {len(ups)}")
        else:
            u = ups[0]
            if u.get("target-branch") != "develop":
                fail("dependabot.yml github-actions updates must target develop (feature work never lands on main directly)")
            if (u.get("schedule") or {}).get("interval") != "monthly":
                fail("dependabot.yml github-actions schedule must be monthly")
            if not any("*" in (g.get("patterns") or []) for g in (u.get("groups") or {}).values()):
                fail("dependabot.yml must group all github-actions updates into one PR")
            if (u.get("commit-message") or {}).get("prefix") != "chore(ci)":
                fail("dependabot.yml commit-message prefix must be chore(ci)")

    return failures


real = run_contracts(root)

# --- self-test: each contract must FAIL on its target, not merely be present ---
# Each mutant below breaks one workflow by editing it: (file, old text, new text, label), and
# optionally a piece of the message it must be rejected with. The contracts must reject every one, or
# they prove nothing. With the message given, being rejected for some other reason is not enough.
MUTANTS = [
    ("claude.yml",
     "github.event.pull_request.head.repo.full_name == github.repository &&",
     "github.event.pull_request.head.repo.full_name == github.repository ||",
     "pr-review fork gate && -> ||"),
    ("claude.yml",
     "!endsWith(github.actor, '[bot]')",
     "endsWith(github.actor, '[bot]')",
     "pr-review bot gate negated"),
    ("claude.yml",
     "          github_token: ${{ secrets.GITHUB_TOKEN }}\n",
     "",
     "pr-review without github_token"),
    ("claude.yml",
     "contents: read",
     "contents: write",
     "claude.yml can write contents"),
    ("claude.yml",
     "    runs-on: ubuntu-latest\n",
     "    permissions: write-all\n    runs-on: ubuntu-latest\n",
     "pr-review overrides the workflow's permissions"),
    ("claude.yml",
     "\non:\n",
     "\non:\n  issue_comment:\n    types: [created]\n",
     "claude.yml triggered by comments"),
    ("claude.yml",
     "claude-review-${{ github.event.pull_request.number }}",
     "claude-review",
     "claude.yml shares one concurrency group across PRs"),
    ("claude.yml",
     "\njobs:\n",
     "\njobs:\n  extra:\n    runs-on: ubuntu-latest\n    steps: []\n",
     "claude.yml has a second job"),
    ("security-review.yml",
     "github.event.pull_request.head.repo.full_name == github.repository &&",
     "github.event.pull_request.head.repo.full_name == github.repository ||",
     "auto-security-review fork gate && -> ||"),
    ("security-review.yml",
     "\non:\n",
     "\non:\n  push:\n",
     "security-review.yml also triggered by push"),
    ("security-review.yml",
     "types: [opened, synchronize]",
     "types: [opened]",
     "security-review.yml ignores a newer push"),
    ("security-review.yml",
     "group: security-review-${{",
     "group: claude-review-${{",
     "security-review.yml uses claude.yml's concurrency group"),
    ("security-review.yml",
     "          github_token: ${{ secrets.GITHUB_TOKEN }}\n",
     "",
     "auto-security-review without github_token"),
    ("security-review.yml",
     "cancel-in-progress: true",
     "cancel-in-progress: false",
     "security-review.yml keeps older reviews running"),
    ("security-review.yml",
     "      - name: Fail unless the audit completed\n",
     "      - run: gh pr checkout 1\n      - name: Fail unless the audit completed\n",
     "auto-security-review checks out a PR by number before its guard"),
    ("ci.yml",
     "secrets.PRIVATE_NAMES",
     "secrets.DOCS_BOT_TOKEN",
     "a workflow reads a secret outside the allowed set",
     "reads secrets.DOCS_BOT_TOKEN"),
    ("ci.yml",
     "${{ secrets.PRIVATE_NAMES }}",
     "${{ toJSON(secrets) }}",
     "a workflow dumps the whole secrets context",
     "expression `toJSON(secrets)`"),
    ("ci.yml",
     "secrets.PRIVATE_NAMES",
     "secrets['DOCS_BOT_TOKEN']",
     "a workflow indexes the secrets context by name",
     "expression `secrets['DOCS_BOT_TOKEN']`"),
    ("ci.yml",
     "secrets.PRIVATE_NAMES",
     "Secrets.DOCS_BOT_TOKEN",
     "a workflow reads a secret through a differently cased context name",
     "reads secrets.DOCS_BOT_TOKEN"),
    ("ci.yml",
     "${{ secrets.PRIVATE_NAMES }}",
     "${{ toJSON(SECRETS) }}",
     "a workflow dumps the secrets context through a differently cased name",
     "expression `toJSON(SECRETS)`"),
    ("tooling-gap-audit.yml",
     "\non:\n",
     "\non:\n  pull_request_target:\n",
     "a workflow outside the reviews triggered by pull_request_target"),
    ("security-review.yml",
     "      - name: Fail unless the audit completed\n",
     "      - run: echo \"${{ github.head_ref }}\"\n      - name: Fail unless the audit completed\n",
     "a workflow puts the branch name in a script",
     "security-review.yml:auto-security-review puts `${{ github.head_ref }}` in a run: script"),
]

# ci.yml. STEP is a step's name line, to add a key under it. ANYWAY_LINE is the `if:` of a step in checks.
STEP = "      - name: {}\n"
ANYWAY_LINE = "        if: ${{ !cancelled() }}\n"
JOB = "    name: {}\n"

def ci(old, new, label, want):
    MUTANTS.append(("ci.yml", old, new, f"ci.yml: {label}", want))

def ci_add(after, line, label, want):
    ci(after, after + line, label, want)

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
for title, job_id in (("Checks", "checks"), ("Tests", "tests"), ("Docs tooling tests", "docs-tests"), ("Docs settled", "docs-settled")):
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
for guard in GUARDS:
    ci(f"run: .github/scripts/{guard}\n", "run: echo skipped\n", f"checks drops {guard}", f"step that runs `.github/scripts/{guard}`")
ci("run: .github/scripts/check-references.sh\n", "run: .github/scripts/check-references.sh || true\n", "a guard's failure is ignored", "step that runs `.github/scripts/check-references.sh`")
for name in ("Run ShellCheck on all .sh files", "Check reference file integrity", "Install the Claude Code CLI", "Validate every plugin with --strict"):
    ci(STEP.format(name) + ANYWAY_LINE, STEP.format(name), f"`{name}` stops after a failed step", f"step `{name}` needs an if:")
for name in ("Run ShellCheck on all .sh files", "Check reference file integrity", "Validate every plugin with --strict"):
    ci(STEP.format(name) + ANYWAY_LINE, STEP.format(name) + "        if: ${{ !cancelled() && github.base_ref == 'main' }}\n",
       f"`{name}` is skipped on some runs", f"step `{name}` must run every time")
ci("uses: ludeeus/action-shellcheck@", "uses: ludeeus/action-other@", "checks drops ShellCheck", "must run ShellCheck in exactly one step")
ci(STEP.format("Run ShellCheck on all .sh files"), ANYWAY_LINE + STEP.format("Run ShellCheck on all .sh files"),
   "the checkout has a condition", "checks must start with an unconditional checkout")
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

# tests
ci("run-all.sh --skip-slow", "run-all.sh --list", "tests runs no belt", "step that runs `bash tests/run-all.sh --skip-slow`")
ci_add(STEP.format("Load the private-name list"), "        if: github.event_name == 'push'\n", "the private-name list is not loaded on a PR", "tests step-level if: must be None")
ci_add(STEP.format("Install belt dependencies"), "        env:\n          NAMES: ${{ secrets.private_names }}\n", "a second step reads the private names", "in exactly one step, in tests")
ci("        run: pip install jsonschema pyyaml\n", "        run: pip install jsonschema pyyaml && echo \"${{ github.event.pull_request.title }}\"\n",
   "a PR title in a script", "ci.yml:tests puts `${{ github.event.pull_request.title }}` in a run: script")

# docs-tests
ci("fetch-depth: 2", "fetch-depth: 1", "docs-tests has no base to compare with", "docs-tests must start with a checkout at fetch-depth: 2")
ci("steps.scope.outputs.run != 'false'", "steps.scope.outputs.run == 'true'", "an odd answer skips the slow belts", "docs-tests step-level if: must be")
ci("id: scope", "id: changed", "the slow belts read a step that isn't there", "exactly one step with id: scope")
ci("run-all.sh --only-slow", "run-all.sh --only-slow --list", "docs-tests runs no belt", "step that runs `bash tests/run-all.sh --only-slow`")
ci("docs-tooling-changed.sh HEAD^1)\"", "docs-tooling-changed.sh HEAD^1)\" || true", "a crash is read as an answer", "the scope step passes when the script crashes")
ci("docs-tooling-changed.sh HEAD^1)", "docs-tooling-changed.sh HEAD^2)", "compares with the PR's own head", "the scope step on a PR that changes the docs tooling")
ci('[ "$GITHUB_EVENT_NAME" = push ]', '[ "$GITHUB_EVENT_NAME" != push ]', "never runs the slow belts on a PR", "the scope step on a PR that changes the docs tooling")

# docs-settled
ci("fetch-depth: 0", "fetch-depth: 1", "docs-settled cannot see origin/main", "docs-settled must start with a checkout at fetch-depth: 0")
ci("origin/main..HEAD --gate", "origin/main..HEAD", "docs-settled does not gate", "step that runs `bash .claude/skills/release-docs/scripts/docs-detect.sh")
ci("origin/main..HEAD --gate", "HEAD~1..HEAD --gate", "docs-settled checks only the last commit", "step that runs `bash .claude/skills/release-docs/scripts/docs-detect.sh")
ci_add(STEP.format("Fail while the docs owe anything"), "        if: github.base_ref == 'main'\n", "the docs gate is skipped on a feature PR", "docs-settled step-level if: must be None")

missed = []
for fname, old, new, label, *want in MUTANTS:
    path = root / ".github" / "workflows" / fname
    src = path.read_text() if path.exists() else ""
    if old not in src:
        missed.append(f"self-test anchor not found, so the mutant would be vacuous: {label}")
        continue
    with tempfile.TemporaryDirectory() as tmp:
        t = pathlib.Path(tmp)
        shutil.copytree(root / ".github", t / ".github")
        (t / ".github" / "workflows" / fname).write_text(src.replace(old, new, 1))
        found = run_contracts(t)
        if not found:
            missed.append(f"contracts accepted a broken workflow: {label}")
        elif want and not any(want[0] in why for why in found):
            missed.append(f"rejected, but not with `{want[0]}`: {label}\n      got: {found}")

failures = real + missed
if failures:
    print("FAIL: workflow contracts")
    for f in failures:
        print(f"  - {f}")
    sys.exit(1)
print(f"PASS: workflow contracts ({len(MUTANTS)} mutants rejected)")
PY
