#!/usr/bin/env bats
# shellcheck disable=SC2016

# The real git, jq and shellcheck run, in a throwaway repository with one rendered script (no test, as upstream has it)
# and one local script with a test. Each test changes one thing.
setup() {
  load test_helper
  common_setup
  new_repo
  write_file .scaffold/manifest.json '{"files":{".github/scripts/rendered.sh":{"class":"owned"}}}'
  write_script .github/scripts/rendered.sh
  write_script .github/scripts/local.sh
  write_test tests/shell/local.bats
  commit_all base
}

CLEAN=$'#!/usr/bin/env bash\necho ok'
# SC2086: an unquoted variable.
FAULTY=$'#!/usr/bin/env bash\nrm $1'

write_script() { write_file "$1" "${2:-$CLEAN}"; }
write_test() { write_file "$1" $'#!/usr/bin/env bats\n@test "runs" {\n  true\n}'; }
check() { run bash "$SCRIPTS/check-shell-scripts.sh"; }

# expect <status> <text>: the exit status and a part of the output of the last `check`.
expect() {
  [ "$status" -eq "$1" ] || {
    echo "expected exit $1, got $status: $output" >&2
    return 1
  }
  assert_output_has "$2"
}

# without <tool>: $PATH holds only the commands the script needs, except <tool>. rm does nothing: bats clears $TMPDIR.
without() {
  local tool bin="$BATS_TEST_TMPDIR/without-$1"
  mkdir "$bin"
  for tool in bash git jq shellcheck mktemp grep; do
    [ "$tool" = "$1" ] || ln -s "$(type -P "$tool")" "$bin/$tool"
  done
  ln -s "$(type -P true)" "$bin/rm"
  run env PATH="$bin" TMPDIR="$BATS_TEST_TMPDIR" bash "$SCRIPTS/check-shell-scripts.sh"
}

@test "check-shell-scripts: passes when all is clean, and a rendered script needs no test" {
  check
  expect 0 "3 shell files pass"
}

@test "check-shell-scripts: works from a subfolder" {
  cd tests/shell
  check
  expect 0 "3 shell files pass"
}

@test "check-shell-scripts: a shellcheck finding fails, in a .sh, .bash or .bats file anywhere" {
  local file
  for file in tool.sh lib/helper.bash tests/other.bats; do
    write_script "$file" "$FAULTY"
    git add -A
    check
    expect 1 SC2086
    assert_output_has "$file"
    git rm -qf "$file"
  done
}

@test "check-shell-scripts: a finding in a rendered script fails too" {
  write_script .github/scripts/rendered.sh "$FAULTY"
  check
  expect 1 SC2086
}

@test "check-shell-scripts: a file git does not track is not checked" {
  write_script scratch.sh "$FAULTY"
  check
  expect 0 "3 shell files pass"
}

@test "check-shell-scripts: a local script without a test fails and is named" {
  write_script .github/scripts/new-one.sh
  write_script .github/scripts/new-two.sh
  git add -A
  check
  expect 1 ".github/scripts/new-one.sh has no test: add tests/shell/new-one.bats"
  assert_output_has ".github/scripts/new-two.sh has no test: add tests/shell/new-two.bats"
  [[ "$output" != *local.sh* ]]
  [[ "$output" != *rendered.sh* ]]
}

# Such a file would be neither linted nor tested, or would pass on the test of another script (local.bats).
@test "check-shell-scripts: anything but <name>.sh directly in .github/scripts fails, unless it is rendered" {
  local file
  for file in no-extension upper.SH other.ksh local.bash sub/local.sh; do
    write_script ".github/scripts/$file"
    write_test tests/shell/no-extension.bats
    git add -A
    check
    expect 1 ".github/scripts/$file is not a <name>.sh directly in .github/scripts"
    git rm -qrf ".github/scripts/$file"
  done

  write_file .github/scripts/list.txt rendered
  write_file .scaffold/manifest.json '{"files":{".github/scripts/rendered.sh":{},".github/scripts/list.txt":{}}}'
  git add -A
  check
  expect 0 "shell files pass"
}

@test "check-shell-scripts: SHELLCHECK_OPTS in the environment does not silence a finding" {
  write_script .github/scripts/local.sh "$FAULTY"
  SHELLCHECK_OPTS="-S error" check
  expect 1 SC2086
}

@test "check-shell-scripts: a test file that is not tracked does not count" {
  git rm -q --cached tests/shell/local.bats
  check
  expect 1 ".github/scripts/local.sh has no test"
}

@test "check-shell-scripts: a test file without a test does not count" {
  write_file tests/shell/local.bats $'#!/usr/bin/env bats\n# @test "later" {}'
  check
  expect 1 "tests/shell/local.bats holds no @test"
}

@test "check-shell-scripts: a finding does not hide a missing test" {
  write_script .github/scripts/new.sh "$FAULTY"
  git add -A
  check
  expect 1 SC2086
  assert_output_has ".github/scripts/new.sh has no test"
}

@test "check-shell-scripts: a script outside .github/scripts needs no test" {
  write_script scripts/tool.sh
  git add -A
  check
  expect 0 "4 shell files pass"
}

@test "check-shell-scripts: the golden-corpus fixtures are ignored, and nothing else near them" {
  write_script crates/some-crate/tests/golden-corpus/fixtures/a/scripts/bad.sh "$FAULTY"
  git add -A
  check
  expect 0 "3 shell files pass"

  write_script crates/some-crate/tests/other/bad.sh "$FAULTY"
  git add -A
  check
  expect 1 crates/some-crate/tests/other/bad.sh
}

@test "check-shell-scripts: odd filenames are linted and looked up whole" {
  local odd=$'.github/scripts/a b*\n$(touch pwned)'
  write_script "$odd.sh"
  printf '%s\n' "$CLEAN" > ./-dash.sh
  git add -A
  check
  expect 1 "has no test"
  assert_output_has 'a b*\n$(touch pwned).sh'

  write_test "${odd/.github\/scripts/tests/shell}.bats"
  git add -A
  check
  expect 0 "6 shell files pass"

  write_script "$odd.sh" "$FAULTY"
  check
  expect 1 SC2086
  [ ! -e pwned ]
}

@test "check-shell-scripts: a test for another name does not count for a script with a glob in its name" {
  write_script '.github/scripts/loc*.sh'
  git add -A
  check
  expect 1 'has no test: add'
}

@test "check-shell-scripts: fails when the manifest is missing" {
  git rm -q .scaffold/manifest.json
  check
  expect 2 "cannot read .scaffold/manifest.json"
}

# No script is left to look up, so only the check of the manifest itself can fail.
@test "check-shell-scripts: fails when the manifest cannot be used" {
  local text
  git rm -qr .github
  for text in '' 'not json' '{}' '{"files":[]}'; do
    printf '%s' "$text" > .scaffold/manifest.json
    check
    expect 2 'has no `files` object'
  done
  rm .scaffold/manifest.json
  mkdir .scaffold/manifest.json
  check
  expect 2 'has no `files` object'
}

@test "check-shell-scripts: fails when there are no shell files" {
  git rm -qr .github tests
  check
  expect 2 "found no shell files"
}

@test "check-shell-scripts: fails when shellcheck, jq or git is missing" {
  local tool
  for tool in shellcheck jq git; do
    without "$tool"
    expect 2 "$tool is not installed"
  done
  without nothing
  expect 0 "3 shell files pass"
}

@test "check-shell-scripts: fails when git cannot list the files, even after some of them" {
  real_git="$(command -v git)"
  export real_git
  stub git 'if [ "$1 $2" = "ls-files -z" ]; then printf "tests/shell/local.bats\0"; exit 128; fi; exec "$real_git" "$@"'
  check
  expect 2 "git ls-files failed"

  stub git 'if [ "$1 $2 $4" = "ls-files -z .github/scripts" ]; then exit 128; fi; exec "$real_git" "$@"'
  check
  expect 2 "git ls-files failed"
}

@test "check-shell-scripts: fails outside a git repository" {
  cd "$BATS_TEST_TMPDIR"
  check
  expect 2 "not in a git repository"
}
