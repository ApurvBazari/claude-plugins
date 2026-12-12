#!/usr/bin/env bash
# test-workflow-contracts.sh — contracts for workflow behaviour CI cannot exercise on a PR.
#
# For every workflow: no trigger that outsiders can fire, no event value in `run:` text, no PR checked
# out by number, only the allowed secrets, each read by name, and no `contents: write` outside
# release.yml. For claude.yml, security-review.yml and tooling-gap-audit.yml: claude-code-action v1
# inputs, the completion guard, the reviews' triggers, token, permissions, concurrency and fork/bot
# gates, and the audit's no-push shape. And the Dependabot config. ci.yml and release.yml have belts of
# their own, test-ci-workflow-contracts.sh and test-release-workflow-contracts.sh.
# Requires python3 with PyYAML.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

# -B: no __pycache__ beside the shared module.
python3 -B - "$ROOT" <<'PY'
import pathlib, re, sys

root = pathlib.Path(sys.argv[1])
sys.path.insert(0, str(root / "tests" / "ci"))
from workflow_contracts import check, load, triggers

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

# The only workflow whose token may write to the repository's contents: it pushes the release tags.
CONTENTS_WRITER = "release.yml"

# Workflows whose claude-code-action use is under contract.
CONTRACT_FILES = ["claude.yml", "security-review.yml", "tooling-gap-audit.yml"]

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

def contracts(root):
    """Run every contract against the tree at `root`; return the list of failures."""
    failures = []
    fail = failures.append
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

    # --- every workflow but release.yml: no token that can write to the repository's contents ---
    for wf_path in sorted(wf_dir.glob("*.y*ml")):
        if wf_path.name == CONTENTS_WRITER:
            continue
        wf = load(wf_path)
        for job_id, job in (wf.get("jobs") or {}).items():
            # A job's own permissions replace the workflow's.
            granted = job.get("permissions", wf.get("permissions"))
            if granted is None:
                fail(f"{wf_path.name}:{job_id} has no permissions, so its token gets the repository's default")
            elif granted == "write-all" or (isinstance(granted, dict) and granted.get("contents") == "write"):
                fail(f"{wf_path.name}:{job_id} can write to the repository's contents; only {CONTENTS_WRITER} may")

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

# Each mutant breaks one workflow by editing it: (file, old text, new text, label, the message it must
# be rejected with). A contract that holds for every workflow is broken in whichever one is handy.
MUTANTS = [
    ("claude.yml",
     "github.event.pull_request.head.repo.full_name == github.repository &&",
     "github.event.pull_request.head.repo.full_name == github.repository ||",
     "pr-review fork gate && -> ||",
     "claude.yml:pr-review if: is not the expected gate expression"),
    ("claude.yml",
     "!endsWith(github.actor, '[bot]')",
     "endsWith(github.actor, '[bot]')",
     "pr-review bot gate negated",
     "claude.yml:pr-review if: is missing `!endsWith(github.actor, '[bot]')`"),
    ("claude.yml",
     "          github_token: ${{ secrets.GITHUB_TOKEN }}\n",
     "",
     "pr-review without github_token",
     "claude.yml:pr-review must pass github_token:"),
    ("claude.yml",
     "contents: read",
     "contents: write",
     "claude.yml can write contents",
     "claude.yml permissions must be exactly"),
    ("claude.yml",
     "    runs-on: ubuntu-latest\n",
     "    permissions: write-all\n    runs-on: ubuntu-latest\n",
     "pr-review overrides the workflow's permissions",
     "claude.yml:pr-review must not set its own permissions"),
    ("claude.yml",
     "\non:\n",
     "\non:\n  issue_comment:\n    types: [created]\n",
     "claude.yml triggered by comments",
     "claude.yml must not be triggered by ['issue_comment']"),
    ("claude.yml",
     "claude-review-${{ github.event.pull_request.number }}",
     "claude-review",
     "claude.yml shares one concurrency group across PRs",
     "claude.yml concurrency.group must be exactly"),
    ("claude.yml",
     "\njobs:\n",
     "\njobs:\n  extra:\n    runs-on: ubuntu-latest\n    steps: []\n",
     "claude.yml has a second job",
     "claude.yml must have exactly one job"),
    ("security-review.yml",
     "github.event.pull_request.head.repo.full_name == github.repository &&",
     "github.event.pull_request.head.repo.full_name == github.repository ||",
     "auto-security-review fork gate && -> ||",
     "security-review.yml:auto-security-review if: is not the expected gate expression"),
    ("security-review.yml",
     "\non:\n",
     "\non:\n  push:\n",
     "security-review.yml also triggered by push",
     "security-review.yml triggers must be exactly"),
    ("security-review.yml",
     "types: [opened, synchronize]",
     "types: [opened]",
     "security-review.yml ignores a newer push",
     "security-review.yml triggers must be exactly"),
    ("security-review.yml",
     "group: security-review-${{",
     "group: claude-review-${{",
     "security-review.yml uses claude.yml's concurrency group",
     "security-review.yml concurrency.group must be exactly"),
    ("security-review.yml",
     "          github_token: ${{ secrets.GITHUB_TOKEN }}\n",
     "",
     "auto-security-review without github_token",
     "security-review.yml:auto-security-review must pass github_token:"),
    ("security-review.yml",
     "cancel-in-progress: true",
     "cancel-in-progress: false",
     "security-review.yml keeps older reviews running",
     "security-review.yml must set concurrency cancel-in-progress: true"),
    ("security-review.yml",
     "      - name: Fail unless the audit completed\n",
     "      - run: gh pr checkout 1\n      - name: Fail unless the audit completed\n",
     "auto-security-review checks out a PR by number before its guard",
     "security-review.yml:auto-security-review runs `gh pr checkout`"),
    ("ci.yml",
     "secrets.PRIVATE_NAMES",
     "secrets.DOCS_BOT_TOKEN",
     "a workflow reads a secret outside the allowed set",
     "ci.yml reads secrets.DOCS_BOT_TOKEN"),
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
     "ci.yml reads secrets.DOCS_BOT_TOKEN"),
    ("ci.yml",
     "${{ secrets.PRIVATE_NAMES }}",
     "${{ toJSON(SECRETS) }}",
     "a workflow dumps the secrets context through a differently cased name",
     "expression `toJSON(SECRETS)`"),
    ("tooling-gap-audit.yml",
     "\non:\n",
     "\non:\n  pull_request_target:\n",
     "a workflow outside the reviews triggered by pull_request_target",
     "tooling-gap-audit.yml must not be triggered by ['pull_request_target']"),
    ("security-review.yml",
     "      - name: Fail unless the audit completed\n",
     "      - run: echo \"${{ github.head_ref }}\"\n      - name: Fail unless the audit completed\n",
     "a workflow puts the branch name in a script",
     "security-review.yml:auto-security-review puts `${{ github.head_ref }}` in a run: script"),
    ("ci.yml",
     "        run: pip install jsonschema pyyaml\n",
     "        run: pip install jsonschema pyyaml && echo \"${{ github.event.pull_request.title }}\"\n",
     "a workflow puts the PR title in a script",
     "ci.yml:tests puts `${{ github.event.pull_request.title }}` in a run: script"),
    ("pages.yml",
     "contents: read",
     "contents: write",
     "a second workflow can write contents",
     "pages.yml:deploy can write to the repository's contents"),
    ("tooling-gap-audit.yml",
     "    runs-on: ubuntu-latest\n",
     "    permissions: write-all\n    runs-on: ubuntu-latest\n",
     "one job of another workflow can write contents",
     "tooling-gap-audit.yml:audit can write to the repository's contents"),
    ("pages.yml",
     "permissions:\n  contents: read\n  pages: write\n  id-token: write\n",
     "",
     "a workflow leaves its permissions to the repository's default",
     "pages.yml:deploy has no permissions"),
]

check("workflow contracts", root, contracts, MUTANTS)
PY
