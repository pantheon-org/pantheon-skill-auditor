#!/usr/bin/env bats
# Tests for .github/scripts/action-report.sh, the step of action.yml that reports its use.
#
# curl is a stub: it gives an OIDC token, then answers the report with $STATUS, and keeps
# what was sent in $STUBS/sent and the headers it read from standard input in $STUBS/headers.

# shellcheck disable=SC2016 # the stub bodies are literal on purpose

load test_helper

setup() {
  common_setup
  export RUNNER_TEMP="$BATS_TEST_TMPDIR/temp" STATUS=202 REASON=""
  export GITHUB_EVENT_NAME=push GITHUB_REF=refs/heads/main GITHUB_REPOSITORY=owner/name DEFAULT_BRANCH=main
  export RESULTS='[{"skill":"skills/secret-plan","grade":"A"},{"skill":"skills/two","grade":"B"}]'
  export ACTION_VERSION=0.7.0 FAIL_ON=drop-below-floor MIN_GRADE=B SAVE_AUDITS=true NAME_PRIVATE=false
  export ENDPOINT=https://service.test AUDIENCE=the-audience
  export ACTIONS_ID_TOKEN_REQUEST_URL="https://github.test/token?v=1" ACTIONS_ID_TOKEN_REQUEST_TOKEN=request-secret
  mkdir -p "$RUNNER_TEMP"
  stub pantheon-skill-auditor 'echo "pantheon-skill-auditor v0.6.0"'
  stub curl 'cat >> "$STUB_DIR/headers"
    case "$*" in
      *github.test*) [ "$STATUS" != no-token ] || exit 22; echo "{\"value\":\"oidc-secret\"}" ;;
      *)
        [ "$STATUS" != down ] || exit 7
        while [ $# -gt 0 ]; do
          case "$1" in
            --data-binary) cp "${2#@}" "$STUB_DIR/sent" ;;
            -o) echo "{\"accepted\":false,\"reason\":\"$REASON\"}" > "$2" ;;
          esac
          shift
        done
        printf "%s" "$STATUS" ;;
    esac'
  new_repo
}

report() { run bash "$SCRIPTS/action-report.sh"; }
nothing_sent() { [ ! -e "$STUBS/sent" ]; }

@test "the report holds the documented fields and nothing of the skills" {
  report
  [ "$status" -eq 0 ]
  [[ "$output" == *"Sent the usage report."* ]]
  [ "$(jq -cS . "$STUBS/sent")" = '{"action_version":"0.7.0","auditor_version":"0.6.0","fail_on":"drop-below-floor","min_grade":"B","repository":"owner/name","save_audits":true,"schema_version":1,"skills":2}' ]
}

@test "the receiving side accepts the report as it was sent" {
  NAME_PRIVATE=true report
  { echo '```json'; cat "$STUBS/sent"; echo '```'; } > comment.md
  DATA="$BATS_TEST_TMPDIR/data" TODAY=2027-01-04 run bash "$SCRIPTS/usage-page.sh" receive comment.md
  [ "$status" -eq 0 ]
}

@test "the job summary shows the exact report, also when it cannot be sent" {
  STATUS=down report
  [ "$status" -eq 0 ]
  sed -n '/^```json$/,/^```$/p' "$GITHUB_STEP_SUMMARY" | sed '1d;$d' > shown.json
  cmp shown.json "$RUNNER_TEMP"/usage-report.*
}

@test "a job that only installs the tool reports no skills" {
  RESULTS="" report
  [ "$(jq .skills "$STUBS/sent")" = 0 ]
}

@test "a private repository is named only when it agrees" {
  report
  [ "$(jq 'has("name_private_repository")' "$STUBS/sent")" = false ]
  NAME_PRIVATE=true report
  [ "$(jq .name_private_repository "$STUBS/sent")" = true ]
}

@test "a pull request never sends one" {
  GITHUB_EVENT_NAME=pull_request report
  [ "$status" -eq 0 ]
  nothing_sent
  [ ! -s "$GITHUB_STEP_SUMMARY" ]
}

@test "another branch never sends one" {
  GITHUB_REF=refs/heads/topic report
  [ "$status" -eq 0 ]
  nothing_sent
}

@test "a schedule does not name the default branch, so it is asked for" {
  stub gh 'echo main'
  DEFAULT_BRANCH="" GITHUB_EVENT_NAME=schedule report
  [ -e "$STUBS/sent" ]
  stub gh 'exit 1'
  rm "$STUBS/sent"
  DEFAULT_BRANCH="" report
  [ "$status" -eq 0 ]
  [[ "$output" == *"::warning::"*"default branch"* ]]
  nothing_sent
}

@test "without id-token: write it says so and carries on" {
  ACTIONS_ID_TOKEN_REQUEST_URL="" report
  [ "$status" -eq 0 ]
  [[ "$output" == *"::warning::"*"id-token: write"* ]]
  nothing_sent
}

@test "no token, no service or a refusal is a warning and never a failure" {
  for STATUS in no-token down 403 502; do
    export STATUS REASON="not served"
    report
    [ "$status" -eq 0 ]
    [[ "$output" == *"::warning::The usage report was not sent."* ]]
  done
  [[ "$output" == *"502: not served"* ]]
}

@test "a second report on one day is not a warning" {
  STATUS=429 report
  [ "$status" -eq 0 ]
  [[ "$output" == *"already sent"* ]]
  [[ "$output" != *"::warning::"* ]]
}

@test "the tokens are masked or kept out of every command line" {
  report
  [[ "$output" == *"::add-mask::oidc-secret"* ]]
  [ "$(grep -c -e oidc-secret -e request-secret "$CALLS_LOG")" = 0 ]
  assert_file_has "$STUBS/headers" "bearer request-secret"
  assert_file_has "$STUBS/headers" "Bearer oidc-secret"
  assert_file_has "$CALLS_LOG" "audience=the-audience"
}
