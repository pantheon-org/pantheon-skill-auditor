#!/usr/bin/env bash
#
# action-save.sh
#
# Saves an audit beside each skill whose score no longer matches its last saved audit, and
# puts them in one pull request, which it opens or updates. The third step of action.yml,
# run when the caller sets save-audits.
#
# Saves only for the default branch, on a push, a schedule or a run by hand: a pull
# request's code never reaches the token that can write. The audits are written by the
# auditor itself (`evaluate --store`), in a worktree under RUNNER_TEMP, so the caller's
# checkout is left as it was.
#
# Works on bash 3.2 (macOS).
#
# Run from the root of the caller's checkout.
# Env:   RESULTS (the JSON of action-audit.sh), KEEP (audits to keep for each skill),
#        DEFAULT_BRANCH (asked from the API when empty), GH_TOKEN, RUNNER_TEMP,
#        GITHUB_EVENT_NAME, GITHUB_REF, GITHUB_REPOSITORY, GITHUB_SERVER_URL,
#        GITHUB_OUTPUT, GITHUB_STEP_SUMMARY
# Needs: git 2.31, gh, jq, pantheon-skill-auditor 0.6.0
# Exit:  0 saved, or nothing to save; 1 the audits could not be saved

set -euo pipefail

escape() {
  local text="$1"
  text="${text//'%'/%25}"
  text="${text//$'\r'/%0D}"
  text="${text//$'\n'/%0A}"
  printf '%s' "$text"
}
die() {
  echo "::error::$(escape "$1")"
  exit 1
}
# cell <skill>: the name as code in a Markdown table.
cell() {
  local text="${1//|/\\|}"
  printf '\140%s\140' "${text//\`/}"
}

keep="${KEEP:-5}"
case "$keep" in
  '' | *[!0-9]* | 0*) die "keep-audits is '$keep'. Use a whole number, 1 or more." ;;
esac

case "$GITHUB_EVENT_NAME" in
  push | schedule | workflow_dispatch) ;;
  *)
    echo "Audits are not saved on $GITHUB_EVENT_NAME, only on the default branch."
    exit 0
    ;;
esac
[ -n "${GH_TOKEN:-}" ] || die "The token input is empty, so audits cannot be saved."
default="${DEFAULT_BRANCH:-}"
[ -n "$default" ] || default="$(gh api "repos/$GITHUB_REPOSITORY" --jq .default_branch)" || die "Could not read the default branch."
if [ "$GITHUB_REF" != "refs/heads/$default" ]; then
  echo "Audits are saved only on $default, and this run is for $GITHUB_REF."
  exit 0
fi

branch="skill-audits/$default"
tree="$RUNNER_TEMP/pantheon-skill-auditor-save"
git worktree add --quiet --detach --force "$tree" HEAD > /dev/null
trap 'git worktree remove --force "$tree" > /dev/null 2>&1 || true' EXIT
tree="$(cd "$tree" && pwd -P)"

changes="$(mktemp "$RUNNER_TEMP/changes.XXXXXX")"
history="$(mktemp "$RUNNER_TEMP/history.XXXXXX")"
state="$(mktemp "$RUNNER_TEMP/state.XXXXXX")"
body="$(mktemp "$RUNNER_TEMP/body.XXXXXX")"
fell=0

# row <skill> <folder>: one line of the history table, or nothing for an unreadable audit.
# The first versions of the auditor called the total `totalScore`.
row() {
  jq -r --arg skill "$(cell "$1")" --arg date "${2##*/}" '
    (.total // .totalScore) as $total | select($total and .grade)
    | "| \($skill) | \($date) | \(.grade) | \($total)\(if .maxTotal then "/\(.maxTotal)" else "" end) | \(.auditorVersion // "not recorded") |"
  ' "$2/audit.json" 2> /dev/null || true
}

while IFS= read -r skill; do
  # A linked skill is saved where it really is, because git adds nothing behind a link.
  real="$(cd "$tree/$skill" 2> /dev/null && pwd -P)" || real=""
  case "$real" in
    "$tree"/*) skill="${real#"$tree"/}" ;;
    *)
      echo "::warning::$(escape "$skill is not in the commit, so its audit is not saved.")"
      continue
      ;;
  esac
  rc=0
  finding="$(pantheon-skill-auditor check-stored "$tree/$skill" --repo-root "$tree" --json)" || rc=$?
  [ "$rc" -ne 0 ] || continue
  if [ "$rc" -ne 1 ]; then
    echo "::warning::$(escape "The last saved audit of $skill could not be read, so the new one is compared with nothing.")"
    finding='[]'
  fi

  audit="$(pantheon-skill-auditor evaluate "$tree/$skill" --repo-root "$tree" --store --json)" || die "Could not save the audit of $skill."
  jq -e .auditorVersion <<< "$audit" > /dev/null || die "save-audits needs pantheon-skill-auditor 0.6.0 or later. Remove the version input, or raise it."
  pantheon-skill-auditor prune-audits --audits-dir "$tree/$skill/.audits" --keep "$keep" > /dev/null
  # Forced, because a repository may ignore dot folders.
  git -C "$tree" add --all --force -- "$skill/.audits"

  # What the pull request would hold, leaving out the date, so a daily run does not rewrite it.
  jq -c --arg keep "$keep" --arg saved "$(git rev-parse --quiet --verify "HEAD:$skill/.audits" || true)" \
    '[.skill, .total, .grade, .dimensions, .auditorVersion, $keep, $saved]' <<< "$audit" >> "$state"

  # A score is only comparable with one from the same auditor version.
  IFS=$'\t' read -r verdict before now <<< "$(jq -r --argjson audit "$audit" '
    (.[0] // {}) as $f | $audit as $a
    | (if $f.storedTotal == null then "new"
       elif $f.storedAuditorVersion == null then "the auditor version of the earlier audit is not recorded"
       elif $f.storedAuditorVersion != $a.auditorVersion then "auditor \($f.storedAuditorVersion) to \($a.auditorVersion)"
       elif $f.storedTotal > $a.total then "**fell**"
       elif $f.storedTotal < $a.total then "rose"
       else "same total, other dimensions" end)
      + "\t" + (if $f.storedTotal == null then "-" else "\($f.storedGrade) (\($f.storedTotal))" end)
      + "\t\($a.grade) (\($a.total))"' <<< "$finding")"
  [ "$verdict" != "**fell**" ] || fell=$((fell + 1))
  echo "| $(cell "$skill") | $before | $now | $verdict |" >> "$changes"
  for dir in "$tree/$skill/.audits"/*/; do
    case "${dir%/}" in */[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) row "$skill" "${dir%/}" ;; esac
  done >> "$history"
done < <(jq -r '.[] | select(.grade) | .skill' <<< "$RESULTS")

open="$(gh api -X GET "repos/$GITHUB_REPOSITORY/pulls" -f state=open -f "head=${GITHUB_REPOSITORY%%/*}:$branch" -f "base=$default" \
  --jq '.[0] // empty | {number, url: .html_url, body}')" || die "Could not list the pull requests. The job needs the permission pull-requests: write."
number=""
[ -z "$open" ] || number="$(jq -r .number <<< "$open")"

if [ ! -s "$changes" ]; then
  echo "Every score matches its last saved audit, so there is nothing to save."
  if [ -n "$number" ]; then
    gh api "repos/$GITHUB_REPOSITORY/issues/$number/comments" -f body="The scores on \`$default\` match the saved audits again, so there is nothing left to save." > /dev/null
    gh api -X PATCH "repos/$GITHUB_REPOSITORY/pulls/$number" -f state=closed > /dev/null
  fi
  exit 0
fi

mark="<!-- skill-audits: $(git hash-object --stdin < "$state") -->"
title="chore(audits): save skill audits"
case "$fell" in
  0) ;;
  1) title="$title, 1 score fell" ;;
  *) title="$title, $fell scores fell" ;;
esac
{
  echo "$mark"
  echo "The score of each skill below differs from its last saved audit. Merge this to save the new audits in \`.audits/\` beside the skills."
  echo
  echo "| Skill | Last saved | Now | Change |"
  echo "|---|---|---|---|"
  cat "$changes"
  echo
  echo "### Score history"
  echo
  # GitHub refuses a description of more than 65,536 characters.
  if [ "$(wc -c < "$history")" -lt 40000 ]; then
    echo "| Skill | Date | Grade | Score | Auditor |"
    echo "|---|---|---|---|---|"
    cat "$history"
  else
    echo "Too long to show here. Read the \`audit.json\` files in each \`.audits/\` folder."
  fi
  echo
  echo "Each skill keeps its $keep newest audits. The workflow rewrites this branch when a score changes again, so do not push to it."
} > "$body"

if [ -n "$number" ] && jq -e --arg mark "$mark" '(.body // "") | contains($mark)' <<< "$open" > /dev/null; then
  url="$(jq -r .url <<< "$open")"
  echo "The open pull request already holds these audits: $url"
else
  git -C "$tree" -c user.name='github-actions[bot]' -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
    -c commit.gpgsign=false -c core.hooksPath=/dev/null commit --quiet --message "$title"
  # The token goes through the environment, so no process list shows it. The empty value
  # drops the header that actions/checkout may have left, because GitHub refuses two.
  header="http.$GITHUB_SERVER_URL/.extraheader"
  GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0="$header" GIT_CONFIG_VALUE_0="" GIT_CONFIG_KEY_1="$header" \
    GIT_CONFIG_VALUE_1="AUTHORIZATION: basic $(printf 'x-access-token:%s' "$GH_TOKEN" | base64 | tr -d '\n')" \
    git -C "$tree" -c core.hooksPath=/dev/null push --quiet --force "$GITHUB_SERVER_URL/$GITHUB_REPOSITORY" "HEAD:refs/heads/$branch" ||
    die "Could not push the branch $branch. The job needs the permission contents: write."

  said="$(mktemp "$RUNNER_TEMP/said.XXXXXX")"
  if [ -n "$number" ]; then
    url="$(gh api -X PATCH "repos/$GITHUB_REPOSITORY/pulls/$number" -f title="$title" -F "body=@$body" --jq .html_url 2> "$said")" ||
      die "Could not update pull request $number. The job needs the permission pull-requests: write. GitHub said: $(cat "$said")"
  else
    url="$(gh api "repos/$GITHUB_REPOSITORY/pulls" -f title="$title" -f "head=$branch" -f "base=$default" -F "body=@$body" --jq .html_url 2> "$said")" ||
      case "$(cat "$said")" in
        *"not permitted to create"*)
          die "GitHub Actions may not open pull requests here. Turn on 'Allow GitHub Actions to create and approve pull requests' under Settings > Actions > General, or pass an app token as the token input."
          ;;
        *) die "Could not open a pull request. The job needs the permission pull-requests: write. GitHub said: $(cat "$said")" ;;
      esac
  fi
  echo "Saved the audits in $url"
fi

echo "audits-pull-request=$url" >> "$GITHUB_OUTPUT"
{
  echo
  echo "Audits to save: $url"
} >> "$GITHUB_STEP_SUMMARY"
