#!/usr/bin/env bats
# Tests for .github/scripts/usage-page.sh, which keeps usage reports and builds their page.

# shellcheck disable=SC2016 # Markdown fences and cells are literal on purpose

load test_helper

setup() {
  common_setup
  export DATA="$BATS_TEST_TMPDIR/data" TODAY=2027-01-04
  mkdir -p "$DATA"
  GOOD='{"schema_version":1,"repository":"owner/name","action_version":"0.7.0","auditor_version":"0.6.0","skills":2,"fail_on":"drop","min_grade":"B+","save_audits":false}'
}

# receive <json>: as the service posts it.
receive() {
  printf 'Adoption report\n\n```json\n%s\n```\n' "$(jq . <<< "$1" 2> /dev/null || printf '%s' "$1")" > "$WORK/comment.md"
  run bash "$SCRIPTS/usage-page.sh" receive "$WORK/comment.md"
}
# refused <json> <reason>
refused() {
  receive "$1"
  [ "$status" -eq 1 ] && [[ "$output" == *"$2"* ]] && [ -z "$(find "$DATA" -type f)" ]
}
with() { jq -c "$1" <<< "$GOOD"; }

@test "a good report is kept with the day it came" {
  receive "$GOOD"
  [ "$status" -eq 0 ]
  [ "$(jq -r .received "$DATA/owner/name.json")" = 2027-01-04 ]
  [ "$(jq -cS .report "$DATA/owner/name.json")" = "$(jq -cS . <<< "$GOOD")" ]
}

@test "a later report replaces the earlier one" {
  receive "$GOOD"
  TODAY=2027-01-05 receive "$(with '.auditor_version = "0.8.0"')"
  [ "$(find "$DATA" -type f | wc -l | tr -d ' ')" = 1 ]
  [ "$(jq -r .report.auditor_version "$DATA/owner/name.json")" = 0.8.0 ]
}

@test "an unknown field and a missing field are refused" {
  refused "$(with '.skill_names = ["x"]')" "does not name"
  refused "$(with 'del(.skills)')" "skills is missing"
}

@test "every field is checked" {
  refused "$(with '.schema_version = 2')" "schema_version has a value"
  refused "$(with '.skills = "2"')" "skills is not of type"
  refused "$(with '.skills = 1.5')" "skills is not of type"
  refused "$(with '.skills = -1')" "skills is too small"
  refused "$(with '.skills = 100001')" "skills is too large"
  refused "$(with '.fail_on = "never"')" "fail_on has a value"
  refused "$(with '.save_audits = "true"')" "save_audits is not of type"
  refused "$(with '.name_private_repository = false')" "name_private_repository has a value"
  refused "$(with '.auditor_version = "0.6.0 | @someone"')" "auditor_version has a form"
  refused "$(with '.auditor_version = "0.6.0\n"')" "auditor_version has a form"
}

@test "a repository that is no owner/name cannot leave the folder" {
  for name in "../../etc/x" "../x" "owner" "a/b/c" "/x" 'o/$(id)'; do
    refused "$(jq -c --arg name "$name" '.repository = $name' <<< "$GOOD")" "repository has a form"
  done
}

@test "what is not one JSON object in one block is refused" {
  refused "not json" "refused"
  refused "[]" "not an object"
  refused "" "empty"
  refused "$GOOD $GOOD" "more than one"
  echo "no block" > "$WORK/comment.md"
  run bash "$SCRIPTS/usage-page.sh" receive "$WORK/comment.md"
  [ "$status" -eq 1 ]
  { cat "$WORK/comment.md"; head -c 5000 /dev/zero | tr '\0' x; } > "$WORK/long.md"
  run bash "$SCRIPTS/usage-page.sh" receive "$WORK/long.md"
  [ "$status" -eq 1 ]
  [[ "$output" == *"longer"* ]]
}

@test "the page lists each repository with its version and its last report" {
  receive "$GOOD"
  receive "$(with '.repository = "Another/repo" | .save_audits = true')"
  receive "$(with '.repository = "zed/old" | .auditor_version = "0.5.0"')"
  echo "# the page" > "$DATA/README.md"
  run bash "$SCRIPTS/usage-page.sh" render
  [ "$status" -eq 0 ]
  [[ "$output" == *'| 0.6.0 | 2 |'*'| 0.5.0 | 1 |'* ]]
  [[ "$output" == *'| [`Another/repo`](https://github.com/Another/repo) | 2027-01-04 | 0.6.0 | 0.7.0 | 2 | drop | B+ | yes |'*'| [`owner/name`]'*'| no |'*'`zed/old`'* ]]
}

@test "the page says so when nobody has reported" {
  run bash "$SCRIPTS/usage-page.sh" render
  [ "$status" -eq 0 ]
  [[ "$output" == *"No repository has reported yet."* ]]
}

@test "wrong use exits 2" {
  run bash "$SCRIPTS/usage-page.sh"
  [ "$status" -eq 2 ]
  run bash "$SCRIPTS/usage-page.sh" receive
  [ "$status" -eq 2 ]
}
