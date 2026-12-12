#!/usr/bin/env bash
# open-back-merge.sh — after a release is merged into main, open a PR that merges main back into develop.
#
# Usage: open-back-merge.sh <main-sha> [<published-file>]
#
# <main-sha>        the commit main was released at
# <published-file>  optional; one `published <tag>` line for each Release publish-release.sh made. An empty
#                   file means nothing was published. A file that is named but missing, or a line in any
#                   other form, is an error before anything is created.
#
# It fetches develop from origin, and does nothing when develop already contains <main-sha> or when a PR from
# main to develop is already open in this repository. Otherwise it opens one, with a body that tells the owner
# what was published and the two things to do. It only ever opens a PR: it never merges and never pushes.
# One line on stderr says what it did: opened (with the URL), already open (with the number), or not needed.
#
# Env: GITHUB_REPOSITORY  owner/name of the repository (default ApurvBazari/claude-plugins)
#      GH_TOKEN           the token `gh` uses; in GitHub Actions, set it to the workflow's GITHUB_TOKEN
#
# Exit: 0 a PR was opened or none is needed, 1 a lookup or the creation failed, 2 bad usage (a <main-sha>
# that starts with "-" is bad usage). A lookup that
# fails, or that prints something this script can't read, is never taken as "no PR" or "not contained".
set -euo pipefail

repo="${GITHUB_REPOSITORY:-ApurvBazari/claude-plugins}"
pr_limit=1000   # open PRs from main to develop to ask for; forks can have a branch called main too

say() { echo "open-back-merge: $1" >&2; }
problem() { echo "::error::open-back-merge: $1" >&2; }
die() { problem "$1"; exit 1; }

if [[ $# -lt 1 || $# -gt 2 || "$1" == -* ]]; then
  echo "Usage: open-back-merge.sh <main-sha> [<published-file>]" >&2
  exit 2
fi
main_sha="$1"
published_file="${2:-}"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# --- what was published ---

tags=()
if [[ $# -eq 2 ]]; then
  [[ -f "$published_file" ]] || die "the published file '$published_file' doesn't exist"
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" =~ ^published\ ([A-Za-z0-9][A-Za-z0-9._+-]*)$ ]] \
      || die "'$published_file' has a line that isn't 'published <tag>': $line"
    tags+=("${BASH_REMATCH[1]}")
  done <"$published_file"
fi

# --- does develop already have it? ---

git cat-file -e "$main_sha^{commit}" 2>/dev/null || die "git can't find the commit $main_sha"
git fetch --quiet origin "+refs/heads/develop:refs/remotes/origin/develop" || die "cannot fetch develop from origin"
rc=0
git merge-base --is-ancestor "$main_sha" refs/remotes/origin/develop || rc=$?
case "$rc" in
  0) say "not needed: develop already contains $main_sha"; exit 0 ;;
  1) ;;
  *) die "cannot tell whether develop contains $main_sha (git exited $rc)" ;;
esac

# --- is a PR open already? ---

list="$(gh pr list --repo "$repo" --state open --base develop --head main --limit "$pr_limit" \
  --json number,isCrossRepository)" || die "cannot list the open pull requests"
[[ -n "$list" ]] || die "the list of open pull requests came back empty"
existing="$(jq -r 'if type == "array" and all(.[]; (.number | type == "number") and (.isCrossRepository | type == "boolean"))
    then [.[] | select(.isCrossRepository == false) | .number] | map(tostring) | join(" ") else error("not a list of pull requests") end' \
  <<<"$list")" || die "cannot read the list of open pull requests"
if [[ -n "$existing" ]]; then
  say "already open: #${existing%% *} merges main into develop"
  exit 0
fi

# --- open it ---

body="$work/body.md"
{
  if [[ ${#tags[@]} -gt 0 ]]; then
    echo "This run published:"
    echo
    for tag in "${tags[@]}"; do echo "- $tag"; done
  else
    echo "This run published no versions."
  fi
  cat <<'TEXT'

Two things to do:

1. Approve the checks. GitHub Actions opened this pull request, so its checks wait until someone clicks "Approve workflows to run".
2. Merge it with a merge commit, never squash. A squash makes main and develop lose their shared history, and the next release opens another pull request like this one.
TEXT
} >"$body"

url="$(gh pr create --repo "$repo" --base develop --head main \
  --title "Merge main into develop after the release" --body-file "$body")" || die "cannot open the pull request"
say "opened: $url"
