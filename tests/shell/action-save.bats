#!/usr/bin/env bats
# Tests for .github/scripts/action-save.sh, the step of action.yml that saves audits.
#
# The auditor is a stub: a skill's SKILL.md holds "<grade> <total>", AUDITOR says which
# version runs and TODAY the date it writes. GitHub is a bare repository on disk for git,
# and a stub for the API, which keeps the open pull request in $STUBS/pull.

# shellcheck disable=SC2016 # the stub bodies and Markdown cells are literal on purpose

load test_helper

setup() {
  common_setup
  export RUNNER_TEMP="$BATS_TEST_TMPDIR/temp" AUDITOR=0.6.0 TODAY=2026-03-01
  export KEEP=5 DEFAULT_BRANCH=main
  export GITHUB_EVENT_NAME=push GITHUB_REF=refs/heads/main
  export GITHUB_REPOSITORY=owner/name GITHUB_SERVER_URL="file://$BATS_TEST_TMPDIR/host"
  mkdir -p "$RUNNER_TEMP"
  REMOTE="$BATS_TEST_TMPDIR/host/owner/name"
  git init -q --bare "$REMOTE"

  stub pantheon-skill-auditor 'command="$1"; dir="$2"
    case "$command" in
      prune-audits)
        ls -d "$3"/*/ | sort -r | tail -n "+$(($5 + 1))" | while read -r old; do rm -r "$old"; done
        exit ;;
    esac
    read -r grade total < "$dir/SKILL.md"
    version="\"$AUDITOR\""; [ "$AUDITOR" != 0.5.0 ] || version=null
    fresh="{\"skill\":\"${dir##*/}\",\"grade\":\"$grade\",\"total\":$total,\"maxTotal\":140,\"dimensions\":{},\"auditorVersion\":$version}"
    case "$command" in
      check-stored)
        last="$(ls -d "$dir"/.audits/*/ 2> /dev/null | tail -1)"
        [ -n "$last" ] || { echo "[{\"storedTotal\":null}]"; exit 1; }
        jq -e .total "$last/audit.json" > /dev/null 2>&1 || exit 2
        jq --argjson now "$fresh" "if .total == \$now.total then [] else [{storedGrade: .grade, storedTotal: .total, storedAuditorVersion: .auditorVersion}] end" "$last/audit.json" | tee "$STUB_DIR/found"
        [ "$(jq length "$STUB_DIR/found")" = 0 ] ;;
      evaluate)
        mkdir -p "$dir/.audits/$TODAY"
        echo "$fresh" | tee "$dir/.audits/$TODAY/audit.json"
        touch "$dir/.audits/$TODAY/Analysis.md" "$dir/.audits/$TODAY/Remediation.md" ;;
    esac'
  stub gh 'for arg in "$@"; do
      case "$arg" in
        body=@*) cp "${arg#body=@}" "$STUB_DIR/body" ;;
        title=*) echo "${arg#title=}" > "$STUB_DIR/title" ;;
        state=closed) rm "$STUB_DIR/pull" ;;
      esac
    done
    case "$*" in
      *"-X GET"*) [ ! -e "$STUB_DIR/pull" ] || jq -n --rawfile body "$STUB_DIR/body" "{number: 7, url: \"https://github.test/7\", body: \$body}" ;;
      *comments*) ;;
      *) touch "$STUB_DIR/pull"; echo "a notice" >&2; echo https://github.test/7 ;;
    esac'
  new_repo
}

# skill <path> "<grade> <total>": writes and commits it, and lists it in RESULTS.
skill() {
  write_file "$1/SKILL.md" "$2"
  commit_all "$1"
  RESULTS="$(jq -c --arg skill "$1" --arg grade "${2% *}" 'map(select(.skill != $skill)) + [{skill: $skill, grade: $grade}]' <<< "${RESULTS:-[]}")"
  export RESULTS
}
save() { run bash "$SCRIPTS/action-save.sh"; }
# merge: what a person does with the audit pull request.
merge() {
  git fetch -q "$REMOTE" skill-audits/main
  git merge -q --ff-only FETCH_HEAD
  rm -f "$STUBS/pull"
}
saved() { git -C "$REMOTE" ls-tree -r --name-only skill-audits/main | grep .audits; }

@test "a first audit is saved, all three files, in one pull request" {
  skill skills/one "A 130"
  save
  [ "$status" -eq 0 ]
  [ "$(saved | tr '\n' ' ')" = "skills/one/.audits/2026-03-01/Analysis.md skills/one/.audits/2026-03-01/Remediation.md skills/one/.audits/2026-03-01/audit.json " ]
  assert_called "gh api repos/owner/name/pulls -f title=chore(audits): save skill audits -f head=skill-audits/main -f base=main"
  assert_file_has "$STUBS/body" '| `skills/one` | - | A (130) | new |'
  assert_file_has "$GITHUB_OUTPUT" "audits-pull-request=https://github.test/7"
}

@test "merging the pull request starts no other one" {
  skill skills/one "A 130"
  save
  merge
  : > "$CALLS_LOG"
  save
  [ "$status" -eq 0 ]
  assert_output_has "nothing to save"
  refute_called "title="
}

@test "a second change updates the open pull request" {
  skill skills/one "A 130"
  save
  skill .agents/skills/two "B 115"
  save
  [ "$status" -eq 0 ]
  assert_called "gh api -X PATCH repos/owner/name/pulls/7"
  [ "$(grep -c "^gh api repos/owner/name/pulls " "$CALLS_LOG")" -eq 1 ]
  saved | grep -q "^.agents/skills/two/.audits/"
  saved | grep -q "^skills/one/.audits/"
}

@test "a run on another day leaves an unchanged pull request alone" {
  skill skills/one "A 130"
  save
  local before
  before="$(git -C "$REMOTE" rev-parse skill-audits/main)"
  export TODAY=2026-03-02
  save
  [ "$status" -eq 0 ]
  assert_output_has "already holds these audits"
  [ "$(git -C "$REMOTE" rev-parse skill-audits/main)" = "$before" ]
}

@test "a pull request with nothing left to save is closed" {
  skill skills/one "A 130"
  save
  merge
  skill skills/one "B 115"
  save
  skill skills/one "A 130"
  save
  [ "$status" -eq 0 ]
  assert_called "state=closed"
}

@test "a fallen score is in the title, with the history of the skill" {
  skill skills/one "A 130"
  save
  merge
  export TODAY=2026-04-01
  skill skills/one "B 115"
  save
  [ "$(cat "$STUBS/title")" = "chore(audits): save skill audits, 1 score fell" ]
  assert_file_has "$STUBS/body" '| `skills/one` | A (130) | B (115) | **fell** |'
  assert_file_has "$STUBS/body" '| `skills/one` | 2026-03-01 | A | 130/140 | 0.6.0 |'
  assert_file_has "$STUBS/body" '| `skills/one` | 2026-04-01 | B | 115/140 | 0.6.0 |'
}

@test "a lower score from another auditor version is not called a fall" {
  skill skills/one "A 130"
  save
  merge
  export AUDITOR=0.7.0 TODAY=2026-04-01
  skill skills/one "B 115"
  save
  [ "$(cat "$STUBS/title")" = "chore(audits): save skill audits" ]
  assert_file_has "$STUBS/body" "| auditor 0.6.0 to 0.7.0 |"
}

@test "an audit with no version, or in the oldest format, is still shown" {
  write_file skills/one/.audits/2026-01-01/audit.json '{"totalScore":100,"grade":"C"}'
  write_file skills/one/.audits/2026-02-01/audit.json '{"total":130,"grade":"A","dimensions":{}}'
  skill skills/one "B 115"
  save
  [ "$(cat "$STUBS/title")" = "chore(audits): save skill audits" ]
  assert_file_has "$STUBS/body" "is not recorded |"
  assert_file_has "$STUBS/body" '| `skills/one` | 2026-01-01 | C | 100 | not recorded |'
}

@test "an unreadable last audit does not stop the save" {
  write_file skills/one/.audits/2026-02-01/audit.json 'broken'
  skill skills/one "B 115"
  save
  [ "$status" -eq 0 ]
  assert_output_has "::warning::The last saved audit of skills/one could not be read"
  saved | grep -q 2026-03-01
}

@test "keeps as many audits as asked" {
  export KEEP=1
  skill skills/one "A 130"
  save
  merge
  export TODAY=2026-04-01
  skill skills/one "B 115"
  save
  [[ "$(saved)" != *2026-03-01* ]]
  saved | grep -q 2026-04-01
  export KEEP=0
  save
  [ "$status" -eq 1 ]
  assert_output_has "keep-audits is '0'"
}

@test "an ignored .audits folder is saved, and a linked skill where it really is" {
  write_file .gitignore ".audits"
  mkdir skills
  ln -s ../real/one skills/one
  skill real/one "A 130"
  RESULTS='[{"skill":"skills/one","grade":"A"},{"skill":"skills/broken","grade":null}]'
  save
  [ "$status" -eq 0 ]
  saved | grep -q "^real/one/.audits/2026-03-01/audit.json"
}

@test "writes nothing for a pull request or another branch" {
  skill skills/one "A 130"
  local event
  for event in pull_request pull_request_target workflow_run; do
    export GITHUB_EVENT_NAME="$event"
    save
    [ "$status" -eq 0 ]
  done
  export GITHUB_EVENT_NAME=push GITHUB_REF=refs/heads/topic
  save
  [ "$status" -eq 0 ]
  assert_output_has "only on main"
  refute_called gh
  [ -z "$(git -C "$REMOTE" branch)" ]
}

@test "leaves the caller's checkout as it was" {
  skill skills/one "A 130"
  save
  [ -z "$(git status --porcelain)" ]
  [ "$(git worktree list | wc -l)" -eq 1 ]
}

@test "an auditor that records no version is refused" {
  export AUDITOR=0.5.0
  skill skills/one "A 130"
  save
  [ "$status" -eq 1 ]
  assert_output_has "needs pantheon-skill-auditor 0.6.0 or later"
}

@test "names the setting or the permission that is missing" {
  skill skills/one "A 130"
  stub gh 'case "$*" in *"-X GET"*) ;; *) echo "GitHub Actions is not permitted to create or approve pull requests." >&2; exit 1 ;; esac'
  save
  [ "$status" -eq 1 ]
  assert_output_has "Allow GitHub Actions to create and approve pull requests"
  rm -rf "$REMOTE"
  save
  [ "$status" -eq 1 ]
  assert_output_has "contents: write"
}

@test "the token is in no command line" {
  export GH_TOKEN=secret-token
  skill skills/one "A 130"
  save
  [ "$status" -eq 0 ]
  refute_called secret-token
  [[ "$output" != *secret-token* ]]
}
