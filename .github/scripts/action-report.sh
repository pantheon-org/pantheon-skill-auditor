#!/usr/bin/env bash
#
# action-report.sh
#
# Tells pantheon-skill-auditor that this repository uses the action: a small report that
# is written to the job summary before it is sent. The last step of action.yml, run only
# when the caller sets report-usage.
#
# The report holds the fields of .github/usage-report.schema.json and nothing else: no
# skill names, grades, file contents, commits or authors. The job proves which repository
# it is with its own OIDC token from GitHub, so there is no secret to set. The service that
# receives the report keeps one a day for each repository
# (https://github.com/pantheon-org/pantheon-scaffold/blob/main/docs/adoption.md).
#
# Sends only for the default branch, on a push, a schedule or a run by hand.
#
# Works on bash 3.2 (macOS).
#
# Env:   RESULTS (the JSON of action-audit.sh, empty when nothing was audited),
#        ACTION_VERSION, FAIL_ON, MIN_GRADE, SAVE_AUDITS, NAME_PRIVATE (true agrees to name
#        a private repository), DEFAULT_BRANCH (asked from the API when empty), GH_TOKEN,
#        ENDPOINT and AUDIENCE (of the receiving service), GITHUB_EVENT_NAME, GITHUB_REF,
#        GITHUB_REPOSITORY, GITHUB_STEP_SUMMARY, RUNNER_TEMP, and
#        ACTIONS_ID_TOKEN_REQUEST_URL and ACTIONS_ID_TOKEN_REQUEST_TOKEN, which GitHub sets
#        when the job has the permission id-token: write
# Needs: curl, jq, pantheon-skill-auditor; gh when DEFAULT_BRANCH is empty
# Exit:  always 0: a report that is not sent is a warning, never a failed audit

set -euo pipefail

escape() {
  local text="$1"
  text="${text//'%'/%25}"
  text="${text//$'\r'/%0D}"
  text="${text//$'\n'/%0A}"
  printf '%s' "$text"
}
give_up() {
  echo "::warning::$(escape "The usage report was not sent. $1")"
  exit 0
}

case "$GITHUB_EVENT_NAME" in
  push | schedule | workflow_dispatch) ;;
  *)
    echo "No usage report is sent on $GITHUB_EVENT_NAME, only on the default branch."
    exit 0
    ;;
esac
default="${DEFAULT_BRANCH:-}"
[ -n "$default" ] || default="$(gh api "repos/$GITHUB_REPOSITORY" --jq .default_branch 2> /dev/null)" ||
  give_up "Could not read the default branch."
if [ "$GITHUB_REF" != "refs/heads/$default" ]; then
  echo "Usage reports are sent only from $default, and this run is for $GITHUB_REF."
  exit 0
fi

report="$(mktemp "$RUNNER_TEMP/usage-report.XXXXXX")" || give_up "Could not write to RUNNER_TEMP."
# The command prints "pantheon-skill-auditor v0.6.0".
auditor="$(pantheon-skill-auditor version 2> /dev/null | sed -n '1s/.* v\{0,1\}//p')" || auditor=""
[ -n "${RESULTS:-}" ] || RESULTS='[]'
jq -n \
  --arg repository "$GITHUB_REPOSITORY" \
  --arg action "$ACTION_VERSION" \
  --arg auditor "$auditor" \
  --argjson results "$RESULTS" \
  --arg fail_on "$FAIL_ON" \
  --arg min_grade "$MIN_GRADE" \
  --arg save "$SAVE_AUDITS" \
  --arg private "${NAME_PRIVATE:-false}" '
  {
    schema_version: 1,
    repository: $repository,
    action_version: $action,
    auditor_version: $auditor,
    skills: ($results | length),
    fail_on: $fail_on,
    min_grade: $min_grade,
    save_audits: ($save == "true")
  } + if $private == "true" then {name_private_repository: true} else {} end' > "$report" 2> /dev/null ||
  give_up "Could not build it."

{
  echo
  echo "### Usage report"
  echo
  echo "\`report-usage\` is on, so this is sent to pantheon-skill-auditor, which lists the repository on a public page:"
  echo
  echo '```json'
  cat "$report"
  echo '```'
} >> "$GITHUB_STEP_SUMMARY"

if [ -z "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ] || [ -z "${ACTIONS_ID_TOKEN_REQUEST_TOKEN:-}" ]; then
  give_up "The job needs the permission id-token: write."
fi
# The tokens go through standard input, so no process list shows them.
token="$(printf 'header = "Authorization: bearer %s"\n' "$ACTIONS_ID_TOKEN_REQUEST_TOKEN" |
  curl -fsS --max-time 30 --config - "$ACTIONS_ID_TOKEN_REQUEST_URL&audience=$AUDIENCE" 2> /dev/null |
  jq -er '.value' 2> /dev/null)" || give_up "GitHub gave no OIDC token."
echo "::add-mask::$token"

answer="$RUNNER_TEMP/usage-answer.json"
: > "$answer"
status="$(printf 'header = "Authorization: Bearer %s"\n' "$token" |
  curl -sS --max-time 30 --config - -X POST -H "Content-Type: application/json" --data-binary "@$report" \
    -o "$answer" -w '%{http_code}' "$ENDPOINT" 2> /dev/null)" || give_up "The service could not be reached."
case "$status" in
  2??) echo "Sent the usage report." ;;
  429) echo "This repository already sent its usage report today." ;;
  *) give_up "The service answered $status: $(jq -r '.reason // "no reason given"' "$answer" 2> /dev/null || echo "no reason given")." ;;
esac
