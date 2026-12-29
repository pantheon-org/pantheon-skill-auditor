#!/usr/bin/env bash
#
# check-shell-scripts.sh
#
# The lint half of the `shell-scripts` check. Two checks, both always run:
#
#   - shellcheck on every .sh, .bash and .bats file git tracks, except the paths given with --exclude.
#   - every file in .github/scripts/ that pantheon-scaffold does not own is a <name>.sh directly in that
#     folder, so the check above covers it, and has a tests/shell/<name>.bats holding at least one test.
#     The owned ones are read from .scaffold/manifest.json; they are tested in pantheon-scaffold.
#
# A shell file elsewhere is linted but needs no test.
#
# Only tracked files count, so `git add` a new script and its test first. A check that cannot be made (a
# tool, the manifest or the files are missing) fails; it never passes. Works on bash 3.2 (macOS).
#
# Run by the `lint:shell` mise task, which the CI: Shell scripts workflow calls.
#
# Usage: check-shell-scripts.sh [--exclude <glob>]...   (from anywhere in the repository)
#        <glob> is a path from the root of the repository; ** matches any number of folders
# Needs: git, jq, shellcheck
# Exit:  0 clean, 1 a finding or a script without a test, 2 a check could not be made.

set -euo pipefail

manifest=".scaffold/manifest.json"
unset SHELLCHECK_OPTS # it could switch findings off

die() {
  echo "check-shell-scripts: $1" >&2
  exit 2
}

patterns=('*.sh' '*.bash' '*.bats')
while [ "$#" -gt 0 ]; do
  if [ "$1" != --exclude ] || [ -z "${2:-}" ]; then
    die "usage: check-shell-scripts.sh [--exclude <glob>]..."
  fi
  patterns+=(":(exclude,glob)$2")
  shift 2
done

for tool in git jq shellcheck; do
  command -v "$tool" > /dev/null || die "$tool is not installed (mise install)"
done

root="$(git rev-parse --show-toplevel)" || die "not in a git repository"
cd "$root" || die "cannot enter $root"

[ -r "$manifest" ] || die "cannot read $manifest"
[ "$(jq '.files | type == "object"' "$manifest")" = true ] || die "$manifest has no \`files\` object"

list="$(mktemp)" || die "cannot make a temporary file"
trap 'rm -f "$list"' EXIT

# The list goes through a file, not a pipe or <(...), so that a git failure is seen. NUL-separated: a name can hold a newline.
git ls-files -z -- "${patterns[@]}" > "$list" || die "git ls-files failed"

scripts=()
tests=()
while IFS= read -r -d '' file; do
  # `./` keeps a name that starts with a dash from being read as an option.
  case "$file" in
    *.bats) tests+=("./$file") ;;
    *) scripts+=("./$file") ;;
  esac
done < "$list"
count=$((${#scripts[@]} + ${#tests[@]}))
[ "$count" -gt 0 ] || die "found no shell files to check"

status=0

if [ "${#scripts[@]}" -gt 0 ]; then
  shellcheck "${scripts[@]}" || status=1
fi
# bats runs each test in a subshell of its own, so SC2030 and SC2031 (a variable changed in a subshell) report every
# variable that two tests set.
if [ "${#tests[@]}" -gt 0 ]; then
  shellcheck --exclude=SC2030,SC2031 "${tests[@]}" || status=1
fi

git ls-files -z -- .github/scripts > "$list" || die "git ls-files failed"

while IFS= read -r -d '' file; do
  # A seed is written once and then the repository's own, so it needs a test like any other script.
  owned="$(jq --arg path "$file" '.files[$path].class == "owned"' "$manifest")" || die "cannot look up $file in $manifest"
  [ "$owned" != true ] || continue

  name="${file#.github/scripts/}"
  case "$name" in
    */* | .sh) name="" ;;
    *.sh) ;;
    *) name="" ;;
  esac
  if [ -z "$name" ]; then
    printf 'check-shell-scripts: %q is not a <name>.sh directly in .github/scripts, so it would not be linted and tested\n' "$file" >&2
    status=1
    continue
  fi

  test_file="tests/shell/${name%.sh}.bats"
  if ! git ls-files --error-unmatch -- ":(literal)$test_file" > /dev/null 2>&1; then
    printf 'check-shell-scripts: %q has no test: add %q\n' "$file" "$test_file" >&2
    status=1
  elif ! grep -q '^[[:space:]]*@test ' "$test_file"; then
    printf 'check-shell-scripts: %q has no test: %q holds no @test\n' "$file" "$test_file" >&2
    status=1
  fi
done < "$list"

[ "$status" -ne 0 ] || echo "check-shell-scripts: $count shell files pass."
exit "$status"
