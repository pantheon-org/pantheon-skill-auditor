#!/usr/bin/env bats
# shellcheck disable=SC2016

setup() {
  load test_helper
  common_setup
  export GITHUB_REF_NAME=v1.2.3
  echo '[]' > "$STUB_DIR/pulls.json"
  stub_github
}

# A gh over the pull requests in $STUB_DIR/pulls.json: `pr list` filters them by state, label and limit as gh
# does, keeps the --json fields and runs the --jq expression with the real jq, which tests the script's title filter.
# The label calls change that file. $REFUSE is a part of a call that GitHub refuses.
# The body is in a file because a quoted string cannot hold its single quotes.
stub_github() {
  cat > "$STUB_DIR/gh-body" <<'SH'
set -euo pipefail
db="$STUB_DIR/pulls.json"
unexpected() { echo "unexpected gh call: $*" >&2; exit 99; }
update() { jq "$@" "$db" > "$db.new" && mv "$db.new" "$db"; }

if [ -n "${REFUSE:-}" ] && [[ "$*" == *"$REFUSE"* ]]; then
  echo "gh: Resource not accessible by integration (HTTP 403)" >&2
  exit 1
fi

case "$*" in
  "pr list "*)
    shift 2
    repo="" state=open label="" fields="" filter=. limit=30
    while [ $# -gt 0 ]; do
      case "$1" in
        --repo) repo="$2" ;;
        --state) state="$2" ;;
        --label) label="$2" ;;
        --json) fields="$2" ;;
        --jq) filter="$2" ;;
        --limit) limit="$2" ;;
        *) unexpected "pr list $*" ;;
      esac
      shift 2
    done
    [ "$repo" = owner/name ] || unexpected "pr list --repo $repo"
    jq --arg state "$state" --arg label "$label" --arg fields "$fields" --argjson limit "$limit" '
      [.[] | select(.state == $state and ($label == "" or (.labels | index($label))))][:$limit]
      | map(with_entries(select(.key | IN($fields | split(",")[]))))' "$db" | jq -r "$filter"
    ;;
  "label create autorelease: tagged --repo owner/name "*" --force") : > "$STUB_DIR/label-created" ;;
  "api --method POST repos/owner/name/issues/"*"/labels -f labels[]=autorelease: tagged")
    number="${4#repos/owner/name/issues/}"
    update --argjson n "${number%/labels}" 'map(if .number == $n then .labels += ["autorelease: tagged"] else . end)'
    ;;
  "api --method DELETE repos/owner/name/issues/"*"/labels/autorelease:%20pending")
    number="${4#repos/owner/name/issues/}"
    update --argjson n "${number%%/*}" 'map(if .number == $n then .labels -= ["autorelease: pending"] else . end)'
    ;;
  *) unexpected "$*" ;;
esac
SH
  stub gh 'exec bash "$STUB_DIR/gh-body" "$@"'
}

# pull <number> <title> [state] [label]: adds a pull request, merged and pending unless told otherwise.
pull() {
  jq --argjson n "$1" --arg t "$2" --arg s "${3:-merged}" --arg l "${4:-autorelease: pending}" \
    '. + [{number: $n, title: $t, state: $s, labels: [$l]}]' "$STUB_DIR/pulls.json" > "$STUB_DIR/pulls.new"
  mv "$STUB_DIR/pulls.new" "$STUB_DIR/pulls.json"
}

# assert_labels <number> <labels>: the pull request carries exactly these labels, joined with commas.
assert_labels() {
  local actual
  actual="$(jq -r --argjson n "$1" '.[] | select(.number == $n) | .labels | join(",")' "$STUB_DIR/pulls.json")"
  [ "$actual" = "$2" ] || {
    echo "#$1 carries: $actual" >&2
    return 1
  }
}

# assert_changes [call...]: after the first call (the list) come these, in this order, and no more. Only the first five
# words of a call are compared.
assert_changes() {
  local call expected actual
  actual="$(tail -n +2 "$CALLS_LOG" | cut -d ' ' -f 1-5)"
  expected="$(for call in "$@"; do printf '%s\n' "$call"; done)"
  [ "$actual" = "$expected" ] || {
    printf 'expected changes:\n%s\nchanges made:\n%s\n' "$expected" "$actual" >&2
    return 1
  }
}

CREATE="gh label create autorelease: tagged"
add() { echo "gh api --method POST repos/owner/name/issues/$1/labels"; }
remove() { echo "gh api --method DELETE repos/owner/name/issues/$1/labels/autorelease:%20pending"; }

label_release_pr() { run bash "$SCRIPTS/label-release-pr.sh"; }

@test "label-release-pr: exits 0 and changes nothing when no pull request is pending" {
  label_release_pr
  [ "$status" -eq 0 ]
  assert_output_has 'No merged release PR labelled "autorelease: pending" for v1.2.3. Nothing to do.'
  assert_called "gh pr list --repo owner/name --state merged"
  assert_changes
  [ ! -s "$GITHUB_STEP_SUMMARY" ]
}

@test "label-release-pr: creates the label, adds it, then removes the pending one" {
  pull 27 "chore(main): release 1.2.3"
  label_release_pr
  [ "$status" -eq 0 ]
  assert_changes "$CREATE" "$(add 27)" "$(remove 27)"
  assert_labels 27 "autorelease: tagged"
  [ "$output" = 'Labelled release PR #27 "autorelease: tagged" for v1.2.3.' ]
  [ "$(cat "$GITHUB_STEP_SUMMARY")" = '- Labelled release PR #27 "autorelease: tagged" for v1.2.3.' ]
}

@test "label-release-pr: relabels only the pull request of this version" {
  pull 20 "chore(main): release 1.2.2"
  pull 21 "chore(main): release 11.2.3"
  pull 22 "chore(main): release 1.2.30"
  pull 23 "chore(main): release 1.2.3-rc.1"
  pull 24 "fix: a bug found in release 1.2.3 of the tool"
  pull 25 "chore: bump other to 1.2.3"
  pull 27 "chore(main): release 1.2.3"
  label_release_pr
  [ "$status" -eq 0 ]
  assert_changes "$CREATE" "$(add 27)" "$(remove 27)"
}

@test "label-release-pr: changes nothing when only other versions are pending" {
  pull 21 "chore(main): release 11.2.3"
  pull 23 "chore(main): release 1.2.3-rc.1"
  label_release_pr
  [ "$status" -eq 0 ]
  assert_output_has "Nothing to do."
  assert_changes
}

@test "label-release-pr: a prerelease tag matches its own pull request, not the one of the final version" {
  pull 23 "chore(main): release 1.2.3-rc.1"
  pull 27 "chore(main): release 1.2.3"
  GITHUB_REF_NAME=v1.2.3-rc.1 label_release_pr
  [ "$status" -eq 0 ]
  assert_changes "$CREATE" "$(add 23)" "$(remove 23)"
}

@test "label-release-pr: a tag without the leading v matches too" {
  pull 27 "chore(main): release 1.2.3"
  GITHUB_REF_NAME=1.2.3 label_release_pr
  [ "$status" -eq 0 ]
  assert_labels 27 "autorelease: tagged"
}

@test "label-release-pr: leaves pull requests that are not merged or not pending alone" {
  pull 25 "chore(main): release 1.2.3" open
  pull 26 "chore(main): release 1.2.3" merged "autorelease: tagged"
  label_release_pr
  [ "$status" -eq 0 ]
  assert_changes
}

@test "label-release-pr: relabels every pending pull request of the version" {
  pull 27 "chore(main): release 1.2.3"
  pull 28 "chore(main): release 1.2.3"
  label_release_pr
  [ "$status" -eq 0 ]
  assert_changes "$CREATE" "$(add 27)" "$(remove 27)" "$(add 28)" "$(remove 28)"
  [ "$(wc -l < "$GITHUB_STEP_SUMMARY")" -eq 2 ]
}

@test "label-release-pr: fails and changes nothing when the pull requests cannot be read" {
  pull 27 "chore(main): release 1.2.3"
  REFUSE="pr list" label_release_pr
  [ "$status" -ne 0 ]
  assert_output_has "HTTP 403"
  assert_changes
}

@test "label-release-pr: fails before touching the pull request when the label cannot be created" {
  pull 27 "chore(main): release 1.2.3"
  REFUSE="label create" label_release_pr
  [ "$status" -ne 0 ]
  assert_changes "$CREATE"
  [ ! -s "$GITHUB_STEP_SUMMARY" ]
}

@test "label-release-pr: keeps the pending label when the tagged one cannot be added" {
  pull 27 "chore(main): release 1.2.3"
  pull 28 "chore(main): release 1.2.3"
  REFUSE="--method POST" label_release_pr
  [ "$status" -ne 0 ]
  assert_changes "$CREATE" "$(add 27)"
  assert_labels 27 "autorelease: pending"
  [ ! -s "$GITHUB_STEP_SUMMARY" ]
}

@test "label-release-pr: fails without reporting success when the pending label cannot be removed" {
  pull 27 "chore(main): release 1.2.3"
  pull 28 "chore(main): release 1.2.3"
  REFUSE="--method DELETE" label_release_pr
  [ "$status" -ne 0 ]
  assert_changes "$CREATE" "$(add 27)" "$(remove 27)"
  refute_file_has "$GITHUB_STEP_SUMMARY" "Labelled"
}

@test "label-release-pr: fails before any call when the tag name is missing or empty" {
  unset GITHUB_REF_NAME
  label_release_pr
  [ "$status" -ne 0 ]
  assert_output_has "GITHUB_REF_NAME must name the tag"
  GITHUB_REF_NAME="" label_release_pr
  [ "$status" -ne 0 ]
  assert_output_has "GITHUB_REF_NAME must name the tag"
  refute_called "gh "
}

@test "label-release-pr: works when GITHUB_STEP_SUMMARY is not set" {
  unset GITHUB_STEP_SUMMARY
  pull 27 "chore(main): release 1.2.3"
  label_release_pr
  [ "$status" -eq 0 ]
  assert_labels 27 "autorelease: tagged"
}
