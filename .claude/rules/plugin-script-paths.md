---
paths:
  - "notify/**"
  - "handoff/**"
  - "walkthrough/**"
---

# Plugin Script Path Convention

When a SKILL.md, agent, or reference invokes a shell script, use the canonical path form matching the invocation context. Mixing forms causes Claude to resolve paths unpredictably relative to the source file's directory, producing exit-code-127 failures on the first attempt (2026-04-17 release-gate finding B7).

## The three contexts

| Context | Example | Form |
|---|---|---|
| In-plugin script | handoff calls its own `compute-progress.sh` | `${CLAUDE_PLUGIN_ROOT}/scripts/<name>.sh` |
| Another plugin | a skill checks whether notify is installed | Never a path. Ask Claude Code: `claude plugin list --json`, then hand off to that plugin's own skill (e.g. `/notify:setup`) |
| Generated-artifact script (inside hooks written to user project) | A hook written into the project shells out to a script written beside it | `.claude/scripts/<name>.sh` (project-relative) |

## Why `${CLAUDE_PLUGIN_ROOT}`

Bare relative forms (`scripts/foo.sh`, `../scripts/foo.sh`) get resolved from the *source file's* directory when Claude executes them. For a skill at `handoff/skills/pickup/SKILL.md`, that resolves to `handoff/skills/pickup/scripts/foo.sh` — which doesn't exist. `${CLAUDE_PLUGIN_ROOT}` is populated by Claude Code to the plugin's root directory, so the path is always unambiguous.

## Canonical examples

✅ **In-plugin (handoff calling its own script):**

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/compute-progress.sh" "$(pwd)"
```

✅ **Another plugin (a skill checking for notify):**

```bash
claude plugin list --json 2>/dev/null | grep -qE '"id": ?"notify@'
```

❌ Never reach into another plugin's folder (`${CLAUDE_PLUGIN_ROOT}/../notify/...`). Installed plugins live in separate versioned cache folders (`~/.claude/plugins/cache/<marketplace>/<plugin>/<version>/`), so a sibling path only resolves in this development checkout. Each plugin is also submitted to Anthropic's directory on its own, and nothing it loads may point outside its folder.

✅ **Generated hook (written to user's `.claude/scripts/`):**

```jsonc
{
  "hooks": {
    "FileChanged": [
      {
        "command": "bash .claude/scripts/check-deps.sh \"$FILE_PATH\""
      }
    ]
  }
}
```

## Anti-patterns

❌ **Bare relative — resolves unpredictably:**

```bash
bash scripts/compute-progress.sh "$(pwd)"
```

❌ **Parent-relative — works today only by coincidence:**

```bash
bash ../scripts/compute-progress.sh "$(pwd)"
```

❌ **Absolute paths — break across machines:**

```bash
bash /Users/alice/.claude/plugins/handoff/scripts/compute-progress.sh
```

## When `${CLAUDE_PLUGIN_ROOT}` is unset

If the variable isn't populated (unusual — only happens if running outside a plugin context), surface an error pointing to this rule. Do not silently fall back to a relative form.

## Linting

Repository-level audit — every non-generated script reference in plugin SKILL.md, agent files, or references MUST use one of the two plugin-aware forms above:

```bash
grep -rE '`(bash |ls )?\.{0,2}/?scripts/[a-z-]+\.sh' notify/ handoff/ walkthrough/ \
  | grep -v 'CLAUDE_PLUGIN_ROOT' \
  | grep -v '\.claude/scripts/'
# Expect: no output
```
