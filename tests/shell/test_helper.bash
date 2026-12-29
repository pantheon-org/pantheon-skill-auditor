# shellcheck shell=bash disable=SC2034,SC2154,SC2016
# Shared setup for the bats tests of the shell scripts. Rendered by pantheon-scaffold (options.shellScripts): do not edit it here.
#
# Every test file loads it (`load test_helper` in tests/shell/, a relative path elsewhere) and calls `common_setup` from its own
# `setup`. That gives each test:
#   - a private working directory ($WORK) it runs in, and a private $HOME, so nothing leaks from the machine or into it;
#   - a directory of stand-in commands ($STUBS) in front of $PATH, with `gh` and `curl` already stubbed to fail loudly, so a test that
#     forgets to stub a call fails instead of reaching the network;
#   - a log of every stubbed call ($CALLS_LOG), one line per call: the command name, then its arguments joined with spaces;
#   - the variables the workflows set: GH_TOKEN, GH_REPO, GITHUB_STEP_SUMMARY and GITHUB_OUTPUT (both files, empty).
#
# Tests never need the network. `git` is the real one, but only ever runs in a repository the test made under $WORK.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPTS="$REPO_ROOT/.github/scripts"

common_setup() {
  # Set in a git hook and in `git rebase -x`; they would point every git command below at the caller's repository.
  # shellcheck disable=SC2046 # a list of names, split on purpose
  unset $(git rev-parse --local-env-vars) SHELLCHECK_OPTS

  WORK="$BATS_TEST_TMPDIR/work"
  STUBS="$BATS_TEST_TMPDIR/stubs"
  CALLS_LOG="$BATS_TEST_TMPDIR/calls.log"
  mkdir -p "$WORK" "$STUBS" "$BATS_TEST_TMPDIR/home"
  : > "$CALLS_LOG"
  export WORK STUBS CALLS_LOG STUB_DIR="$STUBS"

  export HOME="$BATS_TEST_TMPDIR/home"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_NOSYSTEM=1
  export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.com
  unset GITHUB_TOKEN GH_HOST GITHUB_REPOSITORY GITHUB_ACTIONS

  export GH_TOKEN=test-token GH_REPO=owner/name
  export GITHUB_STEP_SUMMARY="$BATS_TEST_TMPDIR/step-summary.md" GITHUB_OUTPUT="$BATS_TEST_TMPDIR/github-output.txt"
  : > "$GITHUB_STEP_SUMMARY"
  : > "$GITHUB_OUTPUT"

  PATH="$STUBS:$PATH"
  stub gh 'echo "unstubbed gh call: $*" >&2; exit 99'
  stub curl 'echo "unstubbed curl call: $*" >&2; exit 99'
  cd "$WORK" || return 1
}

# stub <name> <body>: puts a command called <name> in front of $PATH. It logs "<name> <args>" to $CALLS_LOG, then runs <body>, a bash
# snippet that sees the arguments as "$@" and the directory it can keep state in as $STUB_DIR. Calling it again replaces the stub.
stub() {
  local name="$1" body="${2:-:}"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'echo "%s $*" >> "$CALLS_LOG"\n' "$name"
    printf '%s\n' "$body"
  } > "$STUBS/$name"
  chmod +x "$STUBS/$name"
}

# assert_called <text>: some stubbed call contained <text>. refute_called: none did.
assert_called() {
  grep -qF -- "$1" "$CALLS_LOG" || {
    echo "expected a call containing: $1" >&2
    echo "calls made:" >&2
    cat "$CALLS_LOG" >&2
    return 1
  }
}
refute_called() {
  if grep -qF -- "$1" "$CALLS_LOG"; then
    echo "did not expect a call containing: $1" >&2
    echo "calls made:" >&2
    cat "$CALLS_LOG" >&2
    return 1
  fi
}

# assert_output_has <text>: the output of the last `run` contains <text> (bats puts stdout and stderr together in $output).
assert_output_has() {
  [[ "$output" == *"$1"* ]] || {
    echo "expected the output to contain: $1" >&2
    echo "output was:" >&2
    echo "$output" >&2
    return 1
  }
}

# assert_file_has <file> <text>: the file contains <text> as a plain string.
assert_file_has() {
  grep -qF -- "$2" "$1" || {
    echo "expected $1 to contain: $2" >&2
    echo "it holds:" >&2
    cat "$1" >&2
    return 1
  }
}

# refute_file_has <file> <text>: the file does not contain <text>.
refute_file_has() {
  if grep -qF -- "$2" "$1"; then
    echo "did not expect $1 to contain: $2" >&2
    cat "$1" >&2
    return 1
  fi
}

# new_repo [dir]: a git repository on branch main with one commit, in $WORK (or <dir>), and the current directory moved into it.
new_repo() {
  local dir="${1:-$WORK/repo}"
  mkdir -p "$dir"
  git -C "$dir" init -q -b main
  echo seed > "$dir/.seed"
  git -C "$dir" add -A
  git -C "$dir" commit -q -m seed
  cd "$dir" || return 1
}

# commit_all <message>: stages and commits everything in the current repository.
commit_all() {
  git add -A
  git commit -q -m "$1"
}

# write_file <path> [text]: writes <text> (default: the path) to <path>, making its folders.
write_file() {
  mkdir -p "$(dirname "$1")"
  printf '%s\n' "${2:-$1}" > "$1"
}
