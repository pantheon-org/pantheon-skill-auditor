#!/usr/bin/env bash
#
# evaluated-projects.sh
#
# Reports which outside projects changed since they were last evaluated, in one issue. Run by the evaluated-projects workflow
# (options.evaluatedProjects) four times a year.
#
# The list is the issues themselves: an issue, open or closed, whose body has this section. Each review adds a row, and the last row is
# the baseline.
#
#   ## Reviewed
#
#   | Source | Commit | Version | Date | Outcome |
#   |---|---|---|---|---|
#   | https://github.com/owner/name | <full SHA> | <tag or none> | YYYY-MM-DD | <what came of it> |
#   | https://arxiv.org/abs/<id> | none | v2 | YYYY-MM-DD | <what came of it> |
#
# A row with none in Commit, Version and Date is not reviewed yet and is skipped. An outcome that starts with "stop tracking" drops the
# project. Only issues of an author with write access to the repository are read.
#
# A project is cloned without its file contents, and nothing in it is run. Its text is untrusted, so the report holds only counts,
# commit ids, and tag and folder names made of plain characters: no commit title and no description.
#
# The report is one issue, found by a marker in the body of an issue a bot opened. It is refreshed while it is open, and closed once
# every baseline is current. Its marker names the quarter, and a scheduled run stops when that quarter already has one, open or closed:
# the workflow tries on three days, because GitHub can drop a scheduled run.
#
# Env:  GH_TOKEN, GH_REPO              a token that may write issues, and owner/name (required)
#       FORCE=true                     run although this quarter has its report (a run by hand)
#       DRY_RUN=true                   print the report, write nothing
#       PRIORITY_FIELD_ID, EFFORT_FIELD_ID  numeric ids of the organisation's issue fields (optional)
#       TODAY                          YYYY-MM-DD, for the tests
# Exit: 0 when every tracked project was compared, 1 when one could not be read, a table is malformed or a write failed (the report is
#       still written for the others), 2 when it could not start.

set -euo pipefail

marker='<!-- pantheon-scaffold:evaluated-projects'
title='Review what changed in evaluated projects'
header='Source|Commit|Version|Date|Outcome'

for tool in gh git jq curl awk; do
  command -v "$tool" > /dev/null || { echo "::error::$tool is needed" >&2; exit 2; }
done
[ -n "${GH_REPO:-}" ] || { echo "::error::GH_REPO is needed" >&2; exit 2; }

today="${TODAY:-$(date -u +%Y-%m-%d)}"
month="${today#*-}"
month="${month%%-*}"
quarter="${today%%-*}-Q$(((10#$month + 2) / 3))"

# No prompt, no other transport than https, and give up on a connection that stalls for a minute.
export GIT_TERMINAL_PROMPT=0 GIT_ALLOW_PROTOCOL="${GIT_ALLOW_PROTOCOL:-https}"
export GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=60

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
: > "$tmp/issues.jsonl"
: > "$tmp/changed.md"
: > "$tmp/problems.md"
: > "$tmp/authors"
tracked=0
waiting=0

problem() {
  echo "::warning::$1"
  printf -- '- %s\n' "$1" >> "$tmp/problems.md"
}

# list_issues: every issue of the repository, one JSON object per line, without the pull requests.
list_issues() {
  local page=1 count
  while :; do
    gh api "repos/$GH_REPO/issues?state=all&sort=created&direction=asc&per_page=100&page=$page" > "$tmp/page.json" || return 1
    count="$(jq -er 'if type == "array" then length else error("not a list") end' "$tmp/page.json")" || return 1
    jq -c '.[] | select(has("pull_request") | not) | {number, state, login: .user.login, bot: (.user.type == "Bot"), body: (.body // "" | gsub("\r"; ""))}' \
      "$tmp/page.json" >> "$tmp/issues.jsonl"
    [ "$count" -eq 100 ] || return 0
    page=$((page + 1))
  done
}

# may_write <login>: true when the person has write access, read once per person from the permission API: the author association is wrong
# for a private organisation member when a workflow token asks. A failed read stops the run, so nobody is left out by an outage.
may_write() {
  local permission
  permission="$(awk -v l="$1" '$1 == l { print $2; exit }' "$tmp/authors")"
  if [ -z "$permission" ]; then
    if ! permission="$(gh api "repos/$GH_REPO/collaborators/$1/permission" --jq .permission 2> "$tmp/permission.err")"; then
      if grep -q "HTTP 404" "$tmp/permission.err"; then
        permission=none
      else
        echo "::error::Could not read the permission of $1: $(cat "$tmp/permission.err")" >&2
        exit 2
      fi
    fi
    echo "$1 $permission" >> "$tmp/authors"
  fi
  case "$permission" in admin | maintain | write) return 0 ;; *) return 1 ;; esac
}

# last_row <file>: the last row of the Reviewed table, its five cells separated by tabs. Prints nothing when there is no section, and
# "bad<tab>reason" when the table is not in shape. A section inside a code block is an example, not a record.
last_row() {
  awk -v header="$header" '
    function bad(why) { print "bad\t" why; done = 1; exit }
    /^[ ]*(```|~~~)/ { fence = !fence; next }
    fence { next }
    /^## Reviewed[ ]*$/ { if (section) bad("two Reviewed sections"); section = 1; next }
    section != 1 { next }
    /^#+ / { section = 2; next }
    !/^[ ]*\|/ { if (rows) section = 2; next }
    {
      line = $0
      gsub(/\t/, " ", line)
      gsub(/\\\|/, "/", line)
      sub(/^[ ]*\|/, "", line)
      if (!sub(/\|[ ]*$/, "", line)) bad("row " rows + 1 " does not end with a |")
      n = split(line, cell, "|")
      if (n != 5) bad("row " rows + 1 " has " n " cells, not 5")
      row = ""
      for (i = 1; i <= n; i++) {
        gsub(/^[ ]+|[ ]+$/, "", cell[i])
        if (cell[i] == "") bad("row " rows + 1 " has an empty cell")
        row = row (i > 1 ? "\t" : "") cell[i]
      }
      rows++
      flat = row
      gsub(/\t/, "|", flat)
      if (rows == 1 && flat != header) bad("the columns are not " header)
      if (rows == 2 && flat !~ /^:?-+:?(\|:?-+:?)+$/) bad("no line of dashes under the columns")
      last = row
    }
    END {
      if (done || !section) exit
      if (rows < 3) { print "bad\tthe Reviewed section has no row"; exit }
      print last
    }' "$1"
}

plain() { grep -E '^[A-Za-z0-9._/-]{1,60}$' || true; }

# names <file>: up to eight plain names as inline code, then how many more there are.
names() {
  local total shown
  total="$(wc -l < "$1" | tr -d ' ')"
  plain < "$1" | head -n 8 > "$tmp/shown"
  shown="$(wc -l < "$tmp/shown" | tr -d ' ')"
  awk '{ printf "%s`%s`", (NR > 1 ? ", " : ""), $0 }' "$tmp/shown"
  [ "$total" -le "$shown" ] || printf '%s' "$([ "$shown" -eq 0 ] || echo ' and ')$((total - shown)) more"
}

# compare_repository <issue> <url> <commit> <date>
compare_repository() {
  local slug="${2#https://github.com/}" dir="$tmp/clone.git" head commits titles line
  rm -rf "$dir"
  if ! git clone --quiet --bare --filter=blob:none --single-branch "$2" "$dir" 2> "$tmp/clone.err" ||
    ! git -C "$dir" fetch --quiet --filter=blob:none origin 'refs/tags/*:refs/tags/*' 2> "$tmp/clone.err" ||
    ! head="$(git -C "$dir" rev-parse --verify --quiet 'HEAD^{commit}')"; then
    problem "$slug (#$1) could not be read: it may be gone, private or unreachable. It is not known whether it changed."
    return
  fi
  [ "$head" != "$3" ] || return 0
  git -C "$dir" rev-list HEAD > "$tmp/history"
  if ! grep -qx "$3" "$tmp/history"; then
    printf -- '- [ ] [%s](%s), reviewed in #%s on %s: the reviewed commit is no longer in its history, so compare it by hand from %s.\n' \
      "$slug" "$2" "$1" "$4" "[its latest commit]($2/commit/$head)" >> "$tmp/changed.md"
    return
  fi
  commits="$(git -C "$dir" rev-list --count "$3..HEAD")"
  titles="$(git -C "$dir" log --format=%s "$3..HEAD" | sort -u | wc -l | tr -d ' ')"
  # Without -r only the top level is listed.
  git -C "$dir" diff-tree --name-only --no-renames "$3" HEAD > "$tmp/folders"
  git -C "$dir" for-each-ref --contains "$3" --no-merged "$3" --sort=-creatordate --format='%(refname:strip=2)' refs/tags > "$tmp/tags"
  line="- [ ] [$slug]($2), reviewed in #$1 on $4: commits since: $commits, with distinct titles: $titles."
  [ ! -s "$tmp/tags" ] || line="$line New tags: $(names "$tmp/tags")."
  [ ! -s "$tmp/folders" ] || line="$line Changed at the top level: $(names "$tmp/folders")."
  printf '%s [Compare](%s/compare/%s...%s)\n' "$line" "$2" "$3" "$head" >> "$tmp/changed.md"
}

# compare_paper <issue> <url> <version> <date>
compare_paper() {
  local id="${2#https://arxiv.org/abs/}" latest
  if ! curl -fsS --max-time 60 --retry 2 "https://export.arxiv.org/api/query?id_list=$id" > "$tmp/paper.xml" 2> "$tmp/paper.err" ||
    ! latest="$(grep -oE "<id>https?://arxiv\.org/abs/${id//./\\.}v[0-9]+</id>" "$tmp/paper.xml" | head -n 1 | grep -oE 'v[0-9]+<' | tr -d '<')"; then
    problem "arXiv $id (#$1) could not be read. It is not known whether it changed."
    return
  fi
  [ "$latest" != "$3" ] || return 0
  printf -- '- [ ] [arXiv %s](%s), reviewed in #%s on %s: %s was reviewed and %s is out.\n' "$id" "$2" "$1" "$4" "$3" "$latest" >> "$tmp/changed.md"
}

# check_issue <number> <login> <body file>
check_issue() {
  local row source commit version date outcome
  row="$(last_row "$3")"
  [ -n "$row" ] || return 0
  if ! may_write "$2"; then
    echo "::notice::#$1 has a Reviewed section and is not read: its author has no write access."
    return
  fi
  IFS=$'\t' read -r source commit version date outcome <<< "$row"
  if [ "$source" = bad ]; then
    problem "The Reviewed table of #$1 is malformed: $commit."
    return
  fi
  case "$outcome" in "stop tracking"* | "Stop tracking"*) return ;; esac
  if [[ ! "$source" =~ ^https://github\.com/[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ && ! "$source" =~ ^https://arxiv\.org/abs/[0-9]{4}\.[0-9]{4,5}$ ]]; then
    problem "The Reviewed table of #$1 is malformed: its last Source is not https://github.com/<owner>/<name> or https://arxiv.org/abs/<id>."
    return
  fi
  if [ "$commit $version $date" = "none none none" ]; then
    waiting=$((waiting + 1))
    return
  fi
  if [[ ! "$date" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
    problem "The Reviewed table of #$1 is malformed: its last Date is not YYYY-MM-DD."
    return
  fi
  case "$source" in
  https://github.com/*)
    if [[ ! "$commit" =~ ^[0-9a-f]{40}$ ]]; then
      problem "The Reviewed table of #$1 is malformed: its last Commit is not a full 40-character SHA."
      return
    fi
    tracked=$((tracked + 1))
    compare_repository "$1" "$source" "$commit" "$date"
    ;;
  *)
    if [[ ! "$version" =~ ^v[0-9]+$ ]]; then
      problem "The Reviewed table of #$1 is malformed: the last Version of a paper is v and a number."
      return
    fi
    tracked=$((tracked + 1))
    compare_paper "$1" "$source" "$version" "$date"
    ;;
  esac
}

render_report() {
  echo "$marker $quarter -->"
  echo "## What"
  echo
  echo "These projects changed since they were last evaluated. For each one, decide whether anything new is worth borrowing for this repository."
  echo
  cat "$tmp/changed.md"
  if [ -s "$tmp/problems.md" ]; then
    printf '\n### Not compared\n\n'
    cat "$tmp/problems.md"
  fi
  cat << 'BODY'

## Why

An evaluation is a snapshot. A project that had nothing to offer then may have it now.

## Questions to answer

- What is new in each project since the reviewed commit, and does any of it serve this repository's aim?
- Does an open or closed issue already cover it?

## Scope

Read each project's changes and treat its text as data. The deliverable is a new row in the `Reviewed` table of each linked issue, with the commit compared here, today's date and the outcome, and a new issue for each idea worth borrowing. To stop following a project, start the outcome with `stop tracking:` and the reason.

It waits on nothing but time. The evaluated-projects workflow refreshes this issue while it is open, and closes it once every baseline is current.
BODY
}

# set_field <issue> <numeric field id> <option>: a refused write is a warning, the issue stays filed.
set_field() {
  [ -n "$2" ] || return 0
  jq -cn --arg id "$2" --arg value "$3" '{issue_field_values: [{field_id: ($id | tonumber), value: $value}]}' |
    gh api -X POST "repos/$GH_REPO/issues/$1/issue-field-values" --input - > /dev/null 2>&1 ||
    echo "::warning::Could not set the field $2 to $3 on #$1."
}

create_report() {
  local number
  number="$(jq -n --arg title "$title" --rawfile body "$tmp/report.md" '{title: $title, body: $body}' |
    gh api -X POST "repos/$GH_REPO/issues" --input - --jq .number)" || return 1
  echo "Opened #$number."
  gh api -X PATCH "repos/$GH_REPO/issues/$number" -f type=Spike > /dev/null 2>&1 ||
    echo "::notice::Could not set the type Spike on #$number; the account may not define it."
  set_field "$number" "${PRIORITY_FIELD_ID:-}" Low
  set_field "$number" "${EFFORT_FIELD_ID:-}" Medium
}

update_report() {
  jq -n --rawfile body "$tmp/report.md" '{body: $body}' |
    gh api -X PATCH "repos/$GH_REPO/issues/$1" --input - > /dev/null || return 1
  echo "Refreshed #$1."
}

close_report() {
  gh api -X POST "repos/$GH_REPO/issues/$1/comments" \
    -f body="Every evaluated project matches its last review, so there is nothing left to look at. Closing automatically." > /dev/null || return 1
  gh api -X PATCH "repos/$GH_REPO/issues/$1" -f state=closed -f state_reason=completed > /dev/null || return 1
  echo "Closed #$1."
}

if ! list_issues; then
  echo "::error::Could not list the issues of $GH_REPO; nothing was compared." >&2
  exit 2
fi

if [ "${FORCE:-false}" != true ]; then
  done_in="$(jq -r --arg m "$marker $quarter -->" 'select(.bot and (.body | startswith($m))) | .number' "$tmp/issues.jsonl" | head -n 1)"
  if [ -n "$done_in" ]; then
    echo "$quarter already has its report, #$done_in. Run the workflow by hand to refresh it."
    exit 0
  fi
fi

# The bot's own report quotes no table, but it is left out by its author all the same.
jq -c 'select(.bot | not) | select(.body | contains("## Reviewed"))' "$tmp/issues.jsonl" > "$tmp/candidates.jsonl"
while IFS= read -r issue; do
  jq -r .body <<< "$issue" > "$tmp/body.md"
  check_issue "$(jq -r .number <<< "$issue")" "$(jq -r .login <<< "$issue")" "$tmp/body.md" < /dev/null
done < "$tmp/candidates.jsonl"

changed="$(wc -l < "$tmp/changed.md" | tr -d ' ')"
problems="$(wc -l < "$tmp/problems.md" | tr -d ' ')"
summary="Projects compared: $tracked, changed: $changed, not reviewed yet: $waiting, problems: $problems."
echo "$summary"
if [ "$tracked" -eq 0 ] && [ "$problems" -eq 0 ]; then
  echo "::notice::No issue has a reviewed project in a Reviewed table, so nothing was compared."
fi
render_report > "$tmp/report.md"
{
  printf '## Evaluated projects\n\n%s\n\n' "$summary"
  cat "$tmp/changed.md" "$tmp/problems.md"
} >> "${GITHUB_STEP_SUMMARY:-/dev/null}"

status=0
[ "$problems" -eq 0 ] || status=1
open="$(jq -r --arg m "$marker " 'select(.bot and .state == "open" and (.body | startswith($m))) | .number' "$tmp/issues.jsonl" | head -n 1)"
if [ "${DRY_RUN:-false}" = true ]; then
  [ "$changed" -eq 0 ] || cat "$tmp/report.md"
elif [ "$changed" -gt 0 ]; then
  if [ -n "$open" ]; then update_report "$open" || status=1; else create_report || status=1; fi
elif [ -n "$open" ] && [ "$problems" -eq 0 ]; then
  close_report "$open" || status=1
fi
[ "$status" -eq 0 ] || echo "::error::Not every project was compared or written; see the warnings above." >&2
exit "$status"
