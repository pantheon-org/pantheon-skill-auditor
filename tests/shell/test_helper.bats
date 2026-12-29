#!/usr/bin/env bats

setup() {
  load test_helper
  common_setup
}

# Git sets these in a hook and in `git rebase -x`. Left set, every git command of a test would act on that repository.
@test "test_helper: git variables of the caller do not reach a test" {
  local victim="$BATS_TEST_TMPDIR/victim" before
  git init -q "$victim"
  git -C "$victim" commit -q --allow-empty -m mine
  before="$(git -C "$victim" rev-parse HEAD)"

  export GIT_DIR="$victim/.git" GIT_WORK_TREE="$victim" GIT_INDEX_FILE="$victim/.git/index"
  common_setup
  new_repo
  write_file a.txt a
  commit_all test

  [ "$(git -C "$victim" rev-parse HEAD)" = "$before" ]
  [ "$(git rev-parse --show-toplevel)" != "$victim" ]
}

@test "test_helper: an unstubbed gh or curl call fails and is named" {
  local tool
  for tool in gh curl; do
    run "$tool" https://example.com
    [ "$status" -eq 99 ]
    [[ "$output" == "unstubbed $tool call: https://example.com" ]]
  done
}
