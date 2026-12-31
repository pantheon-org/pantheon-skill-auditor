#!/usr/bin/env bats
# Tests for .github/scripts/action-audit.sh, the audit step of action.yml.
#
# The auditor is a stub: a skill's SKILL.md holds "<grade> <total>", and a skill with a
# file called `invalid` fails `validate`. CI runs the real binary (ci-action.yml).

# shellcheck disable=SC2016 # the stub bodies and Markdown cells are literal on purpose

load test_helper

setup() {
  common_setup
  export RUNNER_TEMP="$BATS_TEST_TMPDIR/temp"
  export SKILLS=skills FAIL_ON=drop-below-floor MIN_GRADE=B ALLOW_DIRS=evals BASE=""
  mkdir -p "$RUNNER_TEMP"
  stub pantheon-skill-auditor 'case "$1" in
    --version) echo "pantheon-skill-auditor 1.2.3" ;;
    validate)
      for dir in "$@"; do :; done
      echo "::error::from the skill"
      [ ! -e "$dir/warns" ] || exit 2
      [ ! -e "$dir/invalid" ] ;;
    check-stored) cat "$2/.audits/finding" ;;
    evaluate)
      read -r grade total < "$2/SKILL.md"
      [ "$grade" != broken ] || { echo "cannot read" >&2; exit 1; }
      printf "{\"grade\":\"%s\",\"total\":%s,\"maxTotal\":140}\n" "$grade" "$total" ;;
  esac'
  new_repo
}

skill() { write_file "$1/SKILL.md" "$2"; }
audit() { run bash "$SCRIPTS/action-audit.sh"; }
result() { sed -n 's/^results=//p' "$GITHUB_OUTPUT" | jq -r "$1"; }
# from <old> to <new>: one skill, committed at the old grade and then the new one.
from() {
  skill skills/one "$1"
  commit_all old
  BASE="$(git rev-parse HEAD)"
  export BASE
  skill skills/one "$3"
  commit_all new
}

@test "audits every skill in a folder and writes the table and the outputs" {
  skill skills/one "A 130"
  skill skills/group/two "B 115"
  audit
  [ "$status" -eq 0 ]
  [ "$(result 'map(.skill) | join(",")')" = "skills/group/two,skills/one" ]
  assert_file_has "$GITHUB_OUTPUT" "regressed=false"
  assert_file_has "$GITHUB_OUTPUT" "lowest-grade=B"
  assert_file_has "$GITHUB_STEP_SUMMARY" '| `skills/one` |  | A (130) | not compared | passed |'
}

@test "takes several paths, each a skill or a folder, and audits a skill once" {
  skill a/one "A 130"
  skill "b/with space" "A 130"
  export SKILLS=$'  ./a/one/\n\nb\na\n'
  audit
  [ "$status" -eq 0 ]
  [ "$(result 'map(.skill) | join(",")')" = "a/one,b/with space" ]
}

@test "does not search inside a skill, a hidden folder or node_modules" {
  skill skills/one "A 130"
  skill skills/one/assets/example "F 10"
  skill skills/.cache/two "F 10"
  skill skills/node_modules/three "F 10"
  audit
  [ "$status" -eq 0 ]
  [ "$(result length)" = 1 ]
}

@test "a hidden folder that is named is searched" {
  skill .agents/skills/one "A 130"
  export SKILLS=.agents/skills
  audit
  [ "$status" -eq 0 ]
  [ "$(result '.[0].skill')" = .agents/skills/one ]
}

@test "fails when there is nothing to audit" {
  mkdir skills
  audit
  [ "$status" -eq 1 ]
  assert_output_has "Found no SKILL.md"
  export SKILLS=$'\n'
  audit
  [ "$status" -eq 1 ]
  export SKILLS=missing
  audit
  [ "$status" -eq 1 ]
  assert_output_has "is not a folder in the checkout"
}

@test "refuses a path outside the repository" {
  local path
  for path in /etc ../other skills/../../other; do
    export SKILLS="$path"
    audit
    [ "$status" -eq 1 ]
    assert_output_has "stay inside it"
  done
}

@test "refuses an unknown fail-on or min-grade" {
  export FAIL_ON=regression
  audit
  [ "$status" -eq 1 ]
  assert_output_has "fail-on is 'regression'"
  export FAIL_ON=drop MIN_GRADE=E
  audit
  [ "$status" -eq 1 ]
  assert_output_has "min-grade is 'E'"
}

@test "each fail-on value decides on the same changes as documented" {
  local case old new drop below both rest
  # old and new grade, then whether drop, floor and drop-below-floor fail
  for case in "A B 1 0 0" "A C 1 1 1" "C C 0 1 0" "D C 0 1 0" "B A 0 0 0"; do
    read -r old new drop below both <<< "$case"
    from "$old 100" to "$new 90"
    for rest in "drop $drop" "floor $below" "drop-below-floor $both" "none 0"; do
      export FAIL_ON="${rest% *}"
      audit
      echo "$case, $rest: status $status"
      [ "$status" -eq "${rest#* }" ]
    done
    git commit -q --allow-empty -m next
    rm -rf skills
  done
}

@test "a drop shows both grades and is reported before the step fails" {
  from "A 130" to "C 100"
  audit
  [ "$status" -eq 1 ]
  assert_output_has "::error::skills/one: grade fell (A to C, 100/140)"
  assert_file_has "$GITHUB_STEP_SUMMARY" '| `skills/one` | A (130) | C (100) | -30 | **failed**: grade fell |'
  assert_file_has "$GITHUB_OUTPUT" "regressed=true"
  [ "$(result '.[0] | "\(.baseGrade) \(.baseTotal) \(.regressed) \(.failed)"')" = "A 130 true true" ]
}

@test "a new skill must meet the floor, but is not a drop" {
  export BASE
  BASE="$(git rev-parse HEAD)"
  skill skills/one "C 100"
  audit
  [ "$status" -eq 1 ]
  assert_file_has "$GITHUB_STEP_SUMMARY" "| new |"
  export FAIL_ON=drop
  audit
  [ "$status" -eq 0 ]
}

@test "the caller's checkout is left as it was" {
  from "A 130" to "A 131"
  audit
  [ "$status" -eq 0 ]
  [ -z "$(git status --porcelain)" ]
  [ "$(git worktree list | wc -l)" -eq 1 ]
}

@test "fetches a base commit that a shallow checkout lacks" {
  from "A 130" to "C 100"
  git clone -q --depth 1 "file://$PWD" "$WORK/shallow"
  cd "$WORK/shallow"
  audit
  [ "$status" -eq 1 ]
  assert_output_has "grade fell"
}

@test "a base that cannot be read fails drop, and leaves the floor to the default" {
  skill skills/one "A 130"
  commit_all one
  # checkout leaves a FETCH_HEAD behind, which is not the base.
  git fetch -q . HEAD
  export BASE=1111111111111111111111111111111111111111 FAIL_ON=drop
  audit
  [ "$status" -eq 1 ]
  assert_output_has "Set fetch-depth: 0"
  export FAIL_ON=drop-below-floor
  audit
  [ "$status" -eq 0 ]
  assert_output_has "::warning::Could not read the base commit"
}

@test "the all-zero commit of a new branch compares with nothing" {
  skill skills/one "A 130"
  export BASE=0000000000000000000000000000000000000000 FAIL_ON=drop
  audit
  [ "$status" -eq 0 ]
}

@test "an invalid or ungradable skill fails under every value but none" {
  skill skills/one "A 130"
  touch skills/one/invalid
  skill skills/two "broken 0"
  export FAIL_ON=drop
  audit
  [ "$status" -eq 1 ]
  assert_output_has "::error::skills/one: invalid structure"
  assert_output_has "::error::skills/two: could not be graded"
  assert_file_has "$GITHUB_OUTPUT" "lowest-grade=none"
  export FAIL_ON=none
  audit
  [ "$status" -eq 0 ]
}

@test "validation warnings do not fail" {
  skill skills/one "A 130"
  touch skills/one/warns
  audit
  [ "$status" -eq 0 ]
  assert_called "validate structure --allow-dirs=evals"
}

@test "text from a skill cannot run a workflow command or break the table" {
  skill 'skills/a|b%`c' "C 100"
  audit
  [ "$status" -eq 1 ]
  # The auditor's output sits between a stop-commands line and its random token.
  [[ "$output" =~ ::stop-commands::(stop-[0-9]+)$'\n' ]]
  assert_output_has "::${BASH_REMATCH[1]}::"
  assert_output_has '::error::skills/a|b%25`c: below B'
  assert_file_has "$GITHUB_STEP_SUMMARY" '| `skills/a\|b%c` |'
}

@test "a folder with a line break in its name fails instead of hiding a skill" {
  skill skills/one "A 130"
  skill $'skills/group/two\nskills/one' "F 10"
  audit
  [ "$status" -eq 1 ]
  assert_output_has "has a line break in its name"
}

@test "says when a score is below the last saved audit, without failing for it" {
  skill skills/one "B 115"
  write_file skills/one/.audits/finding '[{"storedGrade":"A","storedTotal":130,"storedAuditorVersion":"0.6.0","currentGrade":"B","currentTotal":115,"currentAuditorVersion":"0.6.0"}]'
  audit
  [ "$status" -eq 0 ]
  assert_output_has "::warning::skills/one: scores below its last saved audit, A (130) to B (115)."
  assert_file_has "$GITHUB_STEP_SUMMARY" '- `skills/one`: scores below its last saved audit'
  write_file skills/one/.audits/finding '[{"storedGrade":"A","storedTotal":130,"storedAuditorVersion":"0.5.9","currentGrade":"B","currentTotal":115,"currentAuditorVersion":"0.6.0"}]'
  audit
  assert_output_has "The auditor changed too, from 0.5.9 to 0.6.0"
  write_file skills/one/.audits/finding '[{"storedGrade":"C","storedTotal":100,"currentGrade":"B","currentTotal":115}]'
  audit
  [[ "$output" != *"last saved audit"* ]]
}
