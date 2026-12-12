#!/usr/bin/env bash
# publish-release.sh — publish a release: one annotated tag and one GitHub Release for each plugin version
# that doesn't have them yet, with notes from the plugin's CHANGELOG.md.
#
# Usage: publish-release.sh --check
#        publish-release.sh --plan [--commit SHA] [--title TEXT]
#        publish-release.sh --publish --commit SHA [--title TEXT]
#
# --check  Fails unless every plugin's current version has one changelog section, with text in it, that fits
#          in a Release. Reads the working tree and looks nothing up.
# --plan   Prints one line for each plugin, in marketplace order, then one for the Release to mark Latest:
#            create <tag>         neither the tag nor the Release exists
#            release-only <tag>   the tag exists, its Release doesn't
#            exists <tag>         both exist
#            latest <tag>         or `latest none`
#          It describes --commit (default HEAD), and reads the marketplace and changelogs from that commit.
#          --title is the release PR's title. Without it, the title comes from the commit's message.
# --publish  Makes the same plan, then for each plugin pushes the tag and creates the Release, and last marks
#          one Release Latest. --commit must be the tip of main on origin. Nothing is written until the whole
#          plan is checked, and no tag or Release that exists is moved, changed or deleted, apart from which one
#          is Latest. stdout has one line, `published <tag>`, for each Release made, as soon as it exists;
#          everything else goes to stderr. It stops at the first failure. Running it again does what is left,
#          as long as --commit is still the tip of main. Once main has moved on, the new tip does: a tag that is
#          on origin stays where it is, and a missing one goes on the new tip. Two things then need a hand: a
#          Latest that couldn't be set, and a Release that couldn't be created when the new tip already has a
#          newer version of that plugin. New tags carry the caller's git identity (user.name and user.email).
#
# Env: GITHUB_REPOSITORY  owner/name of the repository (default ApurvBazari/claude-plugins)
#      NOTES_DIR          with --plan: a folder to write <tag>.md to, for each create and release-only
#
# Exit: 0 ok, 1 a check, a lookup or a write failed, 2 bad usage. A lookup that fails is never read as "doesn't
# exist". When --plan fails it prints nothing on stdout. Only a failed write to NOTES_DIR can leave some of
# this run's files there. Files that were there before stay, or are overwritten.
set -euo pipefail

marketplace=".claude-plugin/marketplace.json"
repo="${GITHUB_REPOSITORY:-ApurvBazari/claude-plugins}"
release_limit=1000   # how many Releases to ask for
notes_limit=120000   # characters; GitHub is reported to refuse a Release body over 125,000, its docs give no number
commit=""   # the commit to read files from; empty means the working tree
title=""    # the release PR's title: data, only ever compared word by word

# One entry for each plugin, in marketplace order. load_plugins fills the first four arrays, make_plan the rest.
names=(); versions=(); changelogs=(); tags=()
actions=()       # create, release-only or exists
tag_commits=()   # the commit the tag points at on origin, empty when there is no tag
ships=()         # 1 when this release ships the version, else 0
latest=""        # the tag to mark Latest, empty for none

usage() {
  echo "Usage: publish-release.sh --check | --plan [--commit SHA] [--title TEXT] | --publish --commit SHA [--title TEXT]" >&2
  exit 2
}
say() { echo "publish-release: $1" >&2; }
problem() { echo "::error::publish-release: $1" >&2; }
die() { problem "$1"; exit 1; }

# --- the marketplace ---

# file_at <path> — prints one of the repository's files
file_at() {
  if [[ -n "$commit" ]]; then git cat-file blob "$commit:$1"; else cat "$1"; fi
}

load_plugins() {
  local rows name version source
  file_at "$marketplace" >"$work/marketplace.json" || die "cannot read $marketplace"
  rows="$(jq -r '.plugins[] | [.name, .version, .source]
    | map(if type == "string" and . != "" then . else error("a plugin lacks a name, version or source") end)
    | @tsv' "$work/marketplace.json")" || die "cannot read the plugins in $marketplace"
  [[ -n "$rows" ]] || die "$marketplace lists no plugins"
  while IFS=$'\t' read -r name version source; do
    # Both end up in tags, file names and command arguments.
    [[ "$name" =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]] || die "$marketplace: '$name' can't be used in a tag"
    [[ "$version" =~ ^[0-9][A-Za-z0-9.+-]*$ ]] || die "$marketplace: $name's version '$version' can't be used in a tag"
    names+=("$name"); versions+=("$version"); tags+=("$name-v$version")
    changelogs+=("${source#./}/CHANGELOG.md")
  done <<<"$rows"
}

# --- changelogs ---

# list_sections <file> — one line for each version section, top to bottom: the heading's line number, `ok`
# or `unusable`, and the version. A heading is `## <version> — <date>`. The older styles `## 1.0.0` and
# `## [1.0.0](url) (date)` also start a section, so that the one above ends there, but they are never ok.
# Nor is a section with only blank lines and subheadings. A heading inside a code block is text, but one in
# exactly the release form is refused: the code block above it was probably never closed.
list_sections() {
  LC_ALL=C awk '
    function finish() { if (start) print start, (dated && text ? "ok" : "unusable"), version }
    # How many backticks or tildes s starts with, or 0 when they are too few for a fence.
    function fence(s,   c, len) {
      c = substr(s, 1, 1)
      if (c != "`" && c != "~") return 0
      len = 1
      while (substr(s, len + 1, 1) == c) len++
      return len >= 3 ? len : 0
    }
    function refuse(why) { print why | "cat >&2"; failed = 1; exit 1 }
    {
      rest = $0; sub(/^[ \t]+/, "", rest)
      dated_heading = /^## [^ \t]+ — [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9][ \t\r]*$/
    }
    open {
      if (dated_heading) refuse("line " NR ": a release heading inside the code block that opens on line " opened)
      len = fence(rest)
      if (len >= open && substr(rest, 1, 1) == mark && substr(rest, len + 1) !~ /[^ \t\r]/ \
          && length($0) - length(rest) < indent + 4) open = 0
      next
    }
    {
      # A fence can open on the line of a list item.
      while (sub(/^([-*+]|[0-9]+[.)])[ \t]+/, "", rest)) { }
      len = fence(rest)
      # Backticks after the opening ones make it inline code.
      if (len && !(substr(rest, 1, 1) == "`" && index(substr(rest, len + 1), "`"))) {
        open = len; mark = substr(rest, 1, 1); indent = length($0) - length(rest); opened = NR; text = 1
        next
      }
    }
    dated_heading {
      finish(); start = NR; version = $2; dated = 1; text = 0
      next
    }
    /^## \[?[0-9]+\.[0-9]/ {
      finish(); start = NR; version = $2; dated = 0; text = 0
      sub(/^\[/, "", version); sub(/[]\r].*$/, "", version)
      next
    }
    /[^ \t\r]/ && !/^#/ { text = 1 }
    END {
      if (failed) exit 1
      if (open) refuse("line " opened ": this code block is never closed")
      finish()
    }
  ' "$1"
}

# read_changelog <i> — leaves plugin i's changelog in $work/changelog and its sections in $work/sections. Sets
# $heading to the line of its current version's heading, and $below to that of the next section, or empty.
# Says why and returns 1 when that can't be done.
heading=""; below=""
read_changelog() {
  local path="${changelogs[$1]}" wanted="${versions[$1]}" line state version found=""
  local plugin="${names[$1]} $wanted"
  heading=""; below=""
  file_at "$path" >"$work/changelog" || { problem "$plugin: cannot read $path"; return 1; }
  list_sections "$work/changelog" >"$work/sections" || { problem "$plugin: cannot read the sections of $path"; return 1; }
  while read -r line state version; do
    if [[ -n "$heading" && -z "$below" ]]; then below="$line"; fi
    [[ "$version" == "$wanted" ]] || continue
    found="$found${found:+, }$line"
    if [[ "$state" == ok ]]; then heading="$line"; fi
  done <"$work/sections"
  # The notes would stop at the second one, or go on past it, depending on the tags.
  if [[ "$found" == *,* ]]; then problem "$plugin: $path has more than one heading for this version, on lines $found"; return 1; fi
  [[ -z "$heading" ]] || return 0
  problem "$plugin: $path has no section '## $wanted — <date>' with text in it"
  return 1
}

# --- what is already published ---

# Both loaders leave lines of "<tag> <value>" for lookup to read.
load_tags() {
  git ls-remote --tags origin >"$work/ls-remote" || die "cannot list the tags on origin"
  # An annotated tag has a second line, ending in ^{}, with the commit it points at.
  awk '
    NF != 2 || $1 ~ /[^0-9a-f]/ || (length($1) != 40 && length($1) != 64) || $2 !~ /^refs\/tags\/./ { bad = 1; exit }
    {
      tag = substr($2, length("refs/tags/") + 1)
      if (sub(/\^[{][}]$/, "", tag) || !(tag in commit)) commit[tag] = $1
    }
    END {
      if (bad) exit 1
      for (tag in commit) print tag, commit[tag]
    }
  ' "$work/ls-remote" >"$work/tags" || die "cannot read the list of tags on origin"
}

load_releases() {
  # A draft isn't published, so it doesn't count.
  gh release list --repo "$repo" --exclude-drafts --limit "$release_limit" --json tagName,isPrerelease \
    >"$work/releases.json" \
    || die "cannot list the Releases of $repo"
  # Slurped, so that an empty answer is an error and not an empty list. A full list may lack some Releases.
  jq -rs --argjson limit "$release_limit" '
    if length != 1 or (.[0] | type) != "array" then error("not one list")
    elif (.[0] | length) >= $limit then error("\($limit) Releases or more, so the list may be cut off")
    else .[0][] end
    | if (.tagName | type) == "string" and .tagName != "" and (.isPrerelease | type) == "boolean"
      then "\(.tagName) \(if .isPrerelease then "prerelease" else "released" end)"
      else error("a Release without its tagName or isPrerelease") end' \
    "$work/releases.json" >"$work/releases" || die "cannot read the list of Releases of $repo"
}

# lookup <file> <tag> — prints the tag's value, or nothing when the file doesn't list it
lookup() {
  awk 'BEGIN { tag = ARGV[1]; ARGV[1] = "" } $1 == tag { print $2; exit }' "$2" "$1"
}

# --- the notes ---

# footer <i>
footer() {
  local name="${names[$1]}" path="${changelogs[$1]}"
  cat <<EOF

---

**Install**

\`\`\`
claude plugin marketplace add ApurvBazari/claude-plugins
claude plugin install $name@apurvbazari-plugins
\`\`\`

**Already installed:** run \`claude plugin marketplace update apurvbazari-plugins\`, then \`claude plugin update $name@apurvbazari-plugins\`, and restart Claude Code.

Full history: [\`$path\`](https://github.com/ApurvBazari/claude-plugins/blob/main/$path) · Docs: [apurvbazari.github.io/claude-plugins/$name](https://apurvbazari.github.io/claude-plugins/$name/)
EOF
}

# render_notes <i> <from> <stop> — writes $work/notes/<tag>.md: the changelog that read_changelog left, from
# line <from> up to line <stop> or to its end when <stop> is empty, then the footer. Returns 1, saying so, when
# that is too long for a Release.
render_notes() {
  local out="$work/notes/${tags[$1]}.md" length
  # Blank lines at either end go; the rest is copied as it is.
  LC_ALL=C awk -v from="$2" -v stop="$3" '
    NR < from { next }
    stop != "" && NR >= stop { exit }
    /[^ \t\r]/ { printf "%s%s\n", held, $0; held = ""; started = 1; next }
    started { held = held $0 "\n" }
  ' "$work/changelog" >"$out" || die "cannot write the notes of ${tags[$1]}"
  footer "$1" >>"$out" || die "cannot write the notes of ${tags[$1]}"
  length="$(jq -Rs length "$out")" || die "cannot measure the notes of ${tags[$1]}"
  if [[ "$length" -gt "$notes_limit" ]]; then
    problem "${names[$1]} ${versions[$1]}: the notes have $length characters, more than the $notes_limit allowed here for a Release"
    return 1
  fi
}

# write_current_notes <i> — the notes with the current section only. It goes without its heading, because the
# Release's title already says the version.
write_current_notes() {
  read_changelog "$1" || return 1
  render_notes "$1" "$((heading + 1))" "$below"
}

# write_notes <i> — the notes with every section from the current version down to the newest one below it that
# has a tag, each with its heading. When that is one section, or no version below has a tag, the current one only.
write_notes() {
  local line _ version tagged
  write_current_notes "$1" || return 1
  while read -r line _ version; do
    [[ "$line" -gt "$heading" ]] || continue
    tagged="$(lookup "$work/tags" "${names[$1]}-v$version")" || die "cannot look up the tag of ${names[$1]} $version"
    [[ -n "$tagged" ]] || continue
    [[ "$line" != "$below" ]] || return 0
    render_notes "$1" "$heading" "$line"
    return
  done <"$work/sections"
}

# --- the plan ---

# title_from_commit — sets $title to the commit's subject. GitHub's merge commits have the PR's title as the
# first line of the body instead; git leaves out the blank lines before it. With log.showSignature set, git
# would print the signature first.
title_from_commit() {
  title="$(git log -1 --no-show-signature --format=%s "$commit")" || die "cannot read the message of $commit"
  [[ "$title" == "Merge pull request"* ]] || return 0
  title="$(git log -1 --no-show-signature --format=%b "$commit")" || die "cannot read the message of $commit"
  title="${title%%$'\n'*}"
}

# pick_latest — sets $latest to the first version this release ships that the title names, else to the
# first it ships. A hyphen is part of a word, so `aa-tools` doesn't name `aa`.
pick_latest() {
  local words word i
  words="$(printf '%s\n' "$title" | LC_ALL=C tr -c 'A-Za-z0-9_-' '\n')" || die "cannot split the title into words"
  while IFS= read -r word; do
    for i in "${!names[@]}"; do
      if [[ "${ships[i]}" -eq 1 && "$word" == "${names[i]}" ]]; then latest="${tags[i]}"; return 0; fi
    done
  done <<<"$words"
  for i in "${!names[@]}"; do
    if [[ "${ships[i]}" -eq 1 ]]; then latest="${tags[i]}"; return 0; fi
  done
}

# make_plan — works out everything for $commit and checks it: the arrays above, $latest, and the notes of
# every version to publish in $work/notes. It changes nothing outside $work, and ends the script on any problem.
make_plan() {
  local i tag tagged released action ship failed=0
  load_plugins
  load_tags
  load_releases
  for i in "${!names[@]}"; do
    tag="${tags[i]}"
    tagged="$(lookup "$work/tags" "$tag")" || die "cannot look up the tag $tag"
    released="$(lookup "$work/releases" "$tag")" || die "cannot look up the Release $tag"
    ship=1
    if [[ -n "$tagged" && -n "$released" ]]; then
      action=exists
      # On this commit, an earlier run of the same release published it. On another, an earlier release did.
      if [[ "$tagged" != "$commit" ]]; then ship=0; fi
    elif [[ -n "$tagged" ]]; then
      action=release-only
    elif [[ -n "$released" ]]; then
      problem "a Release named $tag exists, but origin has no such tag: delete the Release or push its tag"
      failed=1; action=""
    else
      action=create
    fi
    actions+=("$action"); tag_commits+=("$tagged"); ships+=("$ship")
    if [[ "$action" == create || "$action" == release-only ]]; then write_notes "$i" || failed=1; fi
  done
  [[ "$failed" -eq 0 ]] || exit 1
  pick_latest
  [[ -n "$latest" ]] || return 0
  # Only a Release made by hand can be one.
  released="$(lookup "$work/releases" "$latest")" || die "cannot look up the Release $latest"
  [[ "$released" != prerelease ]] \
    || die "$latest is a prerelease, and GitHub doesn't take one as Latest. To make it a full Release: gh release edit $latest --repo $repo --prerelease=false"
}

# --- publishing ---

# require_main_tip — ends the script unless $commit is the tip of main on origin. A tag is permanent, so it
# never goes on a commit that isn't merged.
require_main_tip() {
  local tip
  git ls-remote origin refs/heads/main >"$work/main" || die "cannot look up main on origin"
  tip="$(awk '$2 == "refs/heads/main" { print $1 }' "$work/main")" || die "cannot read the tip of main on origin"
  [[ -n "$tip" ]] || die "origin has no branch main"
  [[ "$commit" == "$tip" ]] || die "nothing was published: $commit is not the tip of main on origin, which is $tip"
}

# Without this setting, git makes up a missing name or email from the machine's own.
own_identity=(-c user.useConfigOnly=true)

# check_own_tags — ends the script unless every tag to create can be made here, or is here already as it should
# be: annotated and on $commit. Sets own_tags to 1 for those, and to 0 for the rest.
own_tags=()
check_own_tags() {
  local i own tag failed=0
  for i in "${!names[@]}"; do
    own_tags+=(0)
    [[ "${actions[i]}" == create ]] || continue
    tag="${tags[i]}"
    own="$(git for-each-ref --format='%(objecttype) %(*objecttype) %(*objectname)' "refs/tags/$tag")" \
      || die "cannot look up this clone's tag $tag"
    if [[ -z "$own" ]]; then
      git "${own_identity[@]}" var GIT_COMMITTER_IDENT >/dev/null \
        || die "nothing was published: git needs user.name and user.email to make the tag $tag"
    elif [[ "$own" == "tag commit $commit" ]]; then
      own_tags[i]=1
    else
      problem "nothing was published: this clone has a tag $tag that origin lacks, and it isn't an annotated tag on $commit. To see it: git show refs/tags/$tag. To remove it from this clone, if nobody needs it: git tag -d $tag"
      failed=1
    fi
  done
  [[ "$failed" -eq 0 ]] || exit 1
}

# publish_version <i> — pushes plugin i's tag and creates its Release, as far as they are missing
publish_version() {
  local tag="${tags[$1]}" label="${names[$1]} ${versions[$1]}" there="${tag_commits[$1]}"
  local again="Run this again to finish. If main has moved on, pass its new tip as --commit"
  case "${actions[$1]}" in
    exists)
      say "$tag is already published, on $there"
      return 0 ;;
    release-only)
      say "$tag is already on origin, on $there. It stays there, and gets the Release it lacks" ;;
    create)
      if [[ "${own_tags[$1]}" -eq 0 ]]; then
        git "${own_identity[@]}" tag -a "$tag" -m "$label" "$commit" >&2 || die "cannot make the tag $tag. $again"
      fi
      # This one tag only, and never by force, however the clone is set up: push.followTags would send others
      # along, and without a destination remote.origin.push would choose one, and could force it.
      git push --no-follow-tags origin "refs/tags/$tag:refs/tags/$tag" >&2 \
        || die "origin didn't take the tag $tag, so its Release wasn't made. This clone still has the tag. $again" ;;
  esac
  gh release create "$tag" --repo "$repo" --verify-tag --title "$label" --notes-file "$work/notes/$tag.md" \
    --latest=false >&2 || die "cannot create the Release $tag. $again"
  echo "published $tag"
}

mark_latest() {
  if [[ -z "$latest" ]]; then
    say "this release ships no version, so Latest stays where it is"
    return 0
  fi
  gh release edit "$latest" --repo "$repo" --latest >&2 \
    || die "every Release is out, but $latest couldn't be marked Latest. To do that: gh release edit $latest --repo $repo --latest"
}

# --- the modes ---

check() {
  local i failed=0
  load_plugins
  for i in "${!names[@]}"; do write_current_notes "$i" || failed=1; done
  [[ "$failed" -eq 0 ]] || exit 1
  echo "Every plugin's current version has a changelog section"
}

plan() {
  local i
  make_plan
  if [[ -n "${NOTES_DIR:-}" ]]; then
    mkdir -p "$NOTES_DIR" || die "cannot make the folder $NOTES_DIR"
    for i in "${!names[@]}"; do
      [[ "${actions[i]}" != exists ]] || continue
      cp "$work/notes/${tags[i]}.md" "$NOTES_DIR/" || die "cannot write to $NOTES_DIR"
    done
  fi
  for i in "${!names[@]}"; do echo "${actions[i]} ${tags[i]}"; done
  echo "latest ${latest:-none}"
}

publish() {
  local i
  require_main_tip
  make_plan
  check_own_tags
  for i in "${!names[@]}"; do publish_version "$i"; done
  mark_latest
}

mode="${1:-}"
target=""
titled=0
case "$mode" in --check|--plan|--publish) shift ;; *) usage ;; esac
while [[ $# -gt 0 ]]; do
  [[ "$mode" != --check && $# -ge 2 ]] || usage
  case "$1" in
    --commit) [[ -n "$2" ]] || usage; target="$2" ;;
    --title) title="$2"; titled=1 ;;
    *) usage ;;
  esac
  shift 2
done
[[ "$mode" != --publish || -n "$target" ]] || usage

work="$(mktemp -d)" || die "cannot make a temporary folder"
trap 'rm -rf "$work"' EXIT
mkdir "$work/notes"

if [[ "$mode" == --check ]]; then check; exit 0; fi
target="${target:-HEAD}"
commit="$(git rev-parse --verify --quiet "$target^{commit}")" || die "cannot find the commit $target"
if [[ "$titled" -eq 0 ]]; then title_from_commit; fi
if [[ "$mode" == --publish ]]; then publish; else plan; fi
