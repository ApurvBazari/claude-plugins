"""What the workflow contract belts in this folder share. Standard library and PyYAML only.

test-workflow-contracts.sh holds what is true of every workflow, and the contracts of the workflows
that need only a few. A workflow with a longer list gets a belt of its own,
test-<workflow>-workflow-contracts.sh, shaped like test-ci-workflow-contracts.sh:

    def contracts(root):   # `root` holds .github/; return the faults found, as a list of messages
        ...
    MUTANTS = [(file, old text, new text, label, message), ...]
    check("<title>", root, contracts, MUTANTS)
"""
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

import yaml


def load(path):
    return yaml.safe_load(path.read_text())


def triggers(wf):
    """Return the workflow's `on:` as a dict. YAML 1.1 reads the bare key `on` as True."""
    on = wf.get("on", wf.get(True)) or {}
    if isinstance(on, str):
        on = [on]
    return on if isinstance(on, dict) else dict.fromkeys(on)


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
    """A step's `run` text, or an empty string when it has none."""
    return str(step.get("run", "")).strip()


def execute(script, env, files):
    """Run a step's `run` text as a runner does (`bash -e <file>`), in a scratch folder that holds
    `files`. The PATH is the folder's own bin/: cat, jq, mkdir, sed, and any stub `files` puts there.
    $GITHUB_OUTPUT is the folder's `output`, and $CALLS, for stubs to write to, its `calls`. Return the
    exit code, what it printed, and the text of every file in the folder afterwards, by path."""
    with tempfile.TemporaryDirectory() as tmp:
        t = pathlib.Path(tmp)
        for name, text in {"step.sh": script, "output": "", "calls": "", **files}.items():
            (t / name).parent.mkdir(parents=True, exist_ok=True)
            (t / name).write_text(text)
            (t / name).chmod(0o755)
        (t / "bin").mkdir(exist_ok=True)
        for tool in ("cat", "jq", "mkdir", "sed"):
            (t / "bin" / tool).symlink_to(shutil.which(tool))
        env = {"PATH": str(t / "bin"), "GITHUB_OUTPUT": str(t / "output"), "CALLS": str(t / "calls"), **env}
        ran = subprocess.run([shutil.which("bash"), "-e", str(t / "step.sh")], cwd=t, env=env, text=True,
                             stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
        after = {str(f.relative_to(t)): f.read_text() for f in t.rglob("*") if f.is_file() and not f.is_symlink()}
        return ran.returncode, ran.stdout, after


def check(title, root, contracts, mutants):
    """Print a verdict and exit 1 unless `contracts(root)` finds no fault and every mutant is rejected.

    A mutant is (file, old text, new text, label, message): one edit that breaks a workflow in a copy of
    .github/. The contracts must reject it with a fault that contains `message`, the one it is meant for.
    Being rejected for some other reason is not enough, and neither is an edit that no longer applies."""
    faults = list(contracts(root))
    for fname, old, new, label, message in mutants:
        path = root / ".github" / "workflows" / fname
        src = path.read_text() if path.exists() else ""
        if old not in src:
            faults.append(f"self-test anchor not found, so the mutant would be vacuous: {label}")
            continue
        with tempfile.TemporaryDirectory() as tmp:
            t = pathlib.Path(tmp)
            shutil.copytree(root / ".github", t / ".github")
            (t / ".github" / "workflows" / fname).write_text(src.replace(old, new, 1))
            found = contracts(t)
            if not found:
                faults.append(f"contracts accepted a broken workflow: {label}")
            elif not any(message in why for why in found):
                faults.append(f"rejected, but not with `{message}`: {label}\n      got: {found}")
    if faults:
        print(f"FAIL: {title}")
        for f in faults:
            print(f"  - {f}")
        sys.exit(1)
    print(f"PASS: {title} ({len(mutants)} mutants rejected)")
