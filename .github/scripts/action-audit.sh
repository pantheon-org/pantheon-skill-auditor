#!/usr/bin/env bash
#
# action-audit.sh
#
# Validates and grades each skill, compares its grade with an earlier commit and decides
# whether the step fails. The second step of action.yml, run when the caller names skills.
#
# The earlier commit is checked out in a worktree under RUNNER_TEMP and graded with the
# same binary, so a difference comes from the skill and not from the auditor. Reads only:
# it writes nothing to the caller's checkout.
#
# Works on bash 3.2 (macOS).
#
# Run from the root of the caller's checkout.
# Env:   SKILLS (one path a line: a skill, or a folder of skills), FAIL_ON (floor, drop,
#        drop-below-floor or none), MIN_GRADE (the floor), ALLOW_DIRS (extra folders a
#        skill may hold), BASE (the commit to compare with, may be empty), RUNNER_TEMP,
#        GITHUB_OUTPUT, GITHUB_STEP_SUMMARY
# Needs: git, jq, pantheon-skill-auditor
# Exit:  0 passed, 1 a skill failed or the audit could not be made

set -euo pipefail

# Paths can come from a pull request, so a message must not end early or start a command.
escape() {
  local text="$1"
  text="${text//'%'/%25}"
  text="${text//$'\r'/%0D}"
  text="${text//$'\n'/%0A}"
  printf '%s' "$text"
}
error() { echo "::error::$(escape "$1")"; }
warning() { echo "::warning::$(escape "$1")"; }
die() {
  error "$1"
  exit 1
}

rank() {
  case "$1" in
    A+) echo 8 ;; A) echo 7 ;; B+) echo 6 ;; B) echo 5 ;; C+) echo 4 ;; C) echo 3 ;; D) echo 2 ;; F) echo 1 ;; *) echo 0 ;;
  esac
}

# find_skills <path>: the skills at or below it, by the rules of `validate`: a skill's own
# subtree is not searched, nor are hidden folders, down to six levels.
find_skills() {
  local dir="$1" depth="${2:-0}" child
  # The list holds one path a line, so such a name would hide the skill from the audit.
  case "$dir" in
    *$'\n'*)
      error "The folder '$dir' has a line break in its name." >&2
      return 1
      ;;
  esac
  if [ -f "$dir/SKILL.md" ]; then
    printf '%s\n' "$dir"
    return
  fi
  [ "$depth" -lt 6 ] || return 0
  for child in "$dir"/*/; do
    child="${child%/}"
    case "${child##*/}" in
      '*' | node_modules | __pycache__) continue ;;
    esac
    # A link to a skill counts. A link to any other folder is not searched, because it could loop.
    [ ! -L "$child" ] || [ -f "$child/SKILL.md" ] || continue
    find_skills "$child" $((depth + 1)) || return 1
  done
}

# grade <root> <skill>: "<grade> <total> <maximum>", or nothing when it cannot be graded.
grade() {
  pantheon-skill-auditor evaluate "$1/$2" --repo-root "$1" --json |
    jq -er 'select(.grade and .total) | "\(.grade) \(.total) \(.maxTotal)"' || true
}

# cell <skill>: the name as code in Markdown.
cell() {
  local text="${1//|/\\|}"
  printf '\140%s\140' "${text//\`/}"
}

# below_saved <skill>: how the score compares with the last saved audit, when it is lower.
below_saved() {
  { pantheon-skill-auditor check-stored "$root/$1" --repo-root "$root" --json || true; } | jq -r '
    .[0] // empty | select(.storedTotal != null and .storedTotal > .currentTotal)
    | "scores below its last saved audit, \(.storedGrade) (\(.storedTotal)) to \(.currentGrade) (\(.currentTotal))"
      + (if .storedAuditorVersion == null then ". That audit does not record its auditor version, so a new version may be the cause."
         elif .storedAuditorVersion != .currentAuditorVersion then ". The auditor changed too, from \(.storedAuditorVersion) to \(.currentAuditorVersion), so that may be the cause."
         else "." end)' || true
}

fail_on="${FAIL_ON:-drop-below-floor}"
case "$fail_on" in
  floor | drop | drop-below-floor | none) ;;
  *) die "fail-on is '$fail_on'. Use floor, drop, drop-below-floor or none." ;;
esac
min_grade="${MIN_GRADE:-B}"
floor="$(rank "$min_grade")"
[ "$floor" -gt 0 ] || die "min-grade is '$min_grade'. Use A+, A, B+, B, C+, C, D or F."

root="$(pwd -P)"
list="$(mktemp "$RUNNER_TEMP/skills.XXXXXX")"
while IFS= read -r path || [ -n "$path" ]; do
  path="$(printf '%s' "$path" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//; s#^\./##; s#/*$##')"
  [ -n "$path" ] || continue
  case "/$path/" in
    //* | */../*) die "The skills path '$path' must be relative to the repository and stay inside it." ;;
  esac
  [ -d "$path" ] || die "The skills path '$path' is not a folder in the checkout. Does the job run actions/checkout first?"
  found="$(find_skills "$path")" || exit 1
  # A check that audits nothing must not pass.
  [ -n "$found" ] || die "Found no SKILL.md at or below '$path'."
  printf '%s\n' "$found" >> "$list"
done <<< "${SKILLS:-}"
[ -s "$list" ] || die "The skills input names no path."
LC_ALL=C sort -u -o "$list" "$list"

base="${BASE:-}"
case "$base" in
  *[!0]*) ;;
  *) base="" ;; # the first push of a branch reports an all-zero commit
esac
base_dir=""
if [ -n "$base" ]; then
  case "$base" in -*) die "The base '$base' is not a commit." ;; esac
  # actions/checkout fetches one commit by default.
  base_sha="$(git rev-parse --verify --quiet "$base^{commit}" || true)"
  # FETCH_HEAD counts only after this fetch: checkout leaves its own there, which is the commit under audit.
  if [ -z "$base_sha" ] && git fetch --quiet --no-tags --depth=1 origin "$base" 2> /dev/null; then
    base_sha="$(git rev-parse --verify --quiet 'FETCH_HEAD^{commit}' || true)"
  fi
  base_dir="$RUNNER_TEMP/pantheon-skill-auditor-base"
  if [ -z "$base_sha" ] || ! git worktree add --quiet --detach --force "$base_dir" "$base_sha" > /dev/null 2>&1; then
    base_dir=""
    message="Could not read the base commit $base, so no grade was compared. Set fetch-depth: 0 on actions/checkout."
    [ "$fail_on" != drop ] || die "$message"
    warning "$message"
  else
    trap 'git worktree remove --force "$base_dir" > /dev/null 2>&1 || true' EXIT
  fi
fi

results="$(mktemp "$RUNNER_TEMP/results.XXXXXX")"
rows="$(mktemp "$RUNNER_TEMP/rows.XXXXXX")"
notes="$(mktemp "$RUNNER_TEMP/notes.XXXXXX")"
failed=false
regressed=false
lowest=""

while IFS= read -r skill; do
  # The auditor quotes the skill, so nothing it prints may be read as a workflow command.
  token="stop-$RANDOM$RANDOM$RANDOM"
  echo "::group::$(escape "$skill")"
  echo "::stop-commands::$token"
  rc=0
  pantheon-skill-auditor validate structure "--allow-dirs=${ALLOW_DIRS-evals}" "$root/$skill" 2>&1 || rc=$?
  read -r now total maximum <<< "$(grade "$root" "$skill")"
  at_base=false before="" before_total=""
  if [ -n "$base_dir" ] && [ -f "$base_dir/$skill/SKILL.md" ]; then
    at_base=true
    read -r before before_total _ <<< "$(grade "$base_dir" "$skill")"
  fi
  saved=""
  [ ! -d "$skill/.audits" ] || saved="$(below_saved "$skill")"
  echo
  echo "::$token::"
  echo "::endgroup::"
  if [ "$at_base" = true ] && [ -z "$before" ]; then
    warning "$skill could not be graded on the base commit, so its grade was not compared."
  fi

  if [ -n "$saved" ]; then
    warning "$skill: $saved"
    echo "- $(cell "$skill"): $saved" >> "$notes"
  fi

  now_rank="$(rank "$now")"
  before_rank="$(rank "$before")"
  dropped=false below=false bad=false
  note="passed"
  [ "$before_rank" -eq 0 ] || [ "$now_rank" -eq 0 ] || [ "$now_rank" -ge "$before_rank" ] || dropped=true
  [ "$now_rank" -ge "$floor" ] || below=true
  if [ "$dropped" = true ]; then
    regressed=true
    note="grade fell"
  elif [ "$below" = true ]; then
    note="below $min_grade"
  fi

  case "$fail_on" in
    floor) bad="$below" ;;
    drop) bad="$dropped" ;;
    drop-below-floor)
      if [ "$below" = true ] && { [ "$dropped" = true ] || [ "$before_rank" -eq 0 ]; }; then bad=true; fi
      ;;
  esac
  valid=true
  case "$rc" in
    0 | 2) ;;
    *)
      valid=false
      note="invalid structure"
      [ "$fail_on" = none ] || bad=true
      ;;
  esac
  if [ "$now_rank" -eq 0 ]; then
    now="" note="could not be graded"
    [ "$fail_on" = none ] || bad=true
  fi

  message="$skill: $note"
  [ -z "$now" ] || message="$message (${before:+$before to }$now, $total/$maximum)"
  if [ "$bad" = true ]; then
    failed=true
    error "$message"
  elif [ "$note" != passed ]; then
    warning "$message"
  else
    escape "$message"
    echo
  fi

  change="new"
  [ -n "$base_dir" ] || change="not compared"
  if [ -n "$before" ] && [ -n "$now" ]; then
    change="$((total - before_total))"
    case "$change" in 0 | -*) ;; *) change="+$change" ;; esac
  elif [ "$at_base" = true ]; then
    change="not compared"
  fi
  status="$note"
  [ "$bad" = false ] || status="**failed**: $note"
  echo "| $(cell "$skill") | ${before:+$before ($before_total)} | ${now:+$now ($total)} | $change | $status |" >> "$rows"

  if [ -z "$lowest" ] || [ "$now_rank" -lt "$(rank "$lowest")" ]; then lowest="${now:-none}"; fi
  jq -cn --arg skill "$skill" --arg grade "$now" --arg total "$total" --arg before "$before" --arg before_total "$before_total" \
    --argjson valid "$valid" --argjson regressed "$dropped" --argjson failed "$bad" '
    def text: if . == "" then null else . end;
    def number: if . == "" then null else tonumber end;
    { skill: $skill, grade: ($grade | text), total: ($total | number), baseGrade: ($before | text),
      baseTotal: ($before_total | number), valid: $valid, regressed: $regressed, failed: $failed }' >> "$results"
done < "$list"

{
  echo "### Skill audit"
  echo
  echo "| Skill | Before | Now | Change | Result |"
  echo "|---|---|---|---|---|"
  cat "$rows"
  echo
  if [ -s "$notes" ]; then
    cat "$notes"
    echo
  fi
  echo "Graded by $(pantheon-skill-auditor --version). Fails on: \`$fail_on\`, with \`$min_grade\` as the lowest accepted grade."
} >> "$GITHUB_STEP_SUMMARY"

{
  echo "results=$(jq -cs . "$results")"
  echo "regressed=$regressed"
  echo "lowest-grade=$lowest"
} >> "$GITHUB_OUTPUT"

[ "$failed" = false ]
