# The plugin catalogue query

Plugin and MCP offers come from the local plugin catalogue, by the offer rules in `what-to-write.md`. The skill that runs toolwright (setup or refresh) runs this query itself, because the agents run no commands, and hands the writer the short list as `candidates`. This page is the one home of the query: cite it, don't copy it.

## The signal words

Build them from the reader's brief, a dozen at most. Refresh builds them only from what changed (its own steps say which items):

- each language under `## Languages`, and, where its language-server plugin is named after something else, the word in that name: `pyright` for Python, `gopls` for Go, `jdtls` for Java, `clangd` for C and C++;
- the frameworks under `## Stack` and the services under `## Packages`;
- `github` when a remote under `## Remotes` is on `github.com`.

Each word holds only lower-case letters, digits and hyphens. With no signal word, skip the query: there are no candidates.

## The query

Run it from the project root, in a subshell so the caller's shell stays where it was, with the words joined by `|` in place of `<words>`:

```bash
(cd "<root>" && claude plugin list --available --json | jq -c --arg re '<words>' '[(.installed[]? | {id, installed: true, enabled}), (.available[]? | {id: .pluginId, description, installed: false})] | map(select(.id | test("@(inline|skills-dir|synced)$") | not)) | unique_by(.id) | group_by(.id | split("@")[0]) | map(sort_by((.installed | not), (.id | if endswith("@claude-plugins-official") then 0 elif endswith("@anthropic-plugin-directory") then 1 else 2 end)) | .[0]) | . as $all | [($re | split("|"))[] as $w | $all | map(select(.id | split("@")[0] | test("(^|-)" + $w + "(-|$)"; "i"))) | sort_by((.installed | not), (.id | split("@")[0] | length)) | .[:4][]] | unique_by(.id) | map(.description |= (. // "" | .[:160]))')
```

The query matches each word against plugin names only, so the catalogue's thousands of entries never enter the context:

- A plugin that more than one marketplace lists comes once: the installed one, else `claude-plugins-official`'s, else `anthropic-plugin-directory`'s, else another's.
- Each word keeps at most four plugins, installed ones first, then the shortest names, so a broad word can't push out another word's plugin.

Each candidate is `<name>@<marketplace>`, its description, whether it is installed, and for an installed one whether it is on in this project (`enabled`).

## When there are none

The candidates are `none` when the command fails or is refused, when `claude` or `jq` isn't there, or when the list comes back empty. The skill then makes no catalogue offers, and its summary says why.
