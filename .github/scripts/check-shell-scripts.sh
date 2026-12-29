#!/usr/bin/env bash
#
# check-shell-scripts.sh
#
# The lint half of the shell gate. Two checks, both always run:
#
#   - shellcheck on every .sh, .bash and .bats file git tracks. The golden-corpus
#     fixtures (crates/*/tests/golden-corpus/) are left out: they are input for the
#     auditor's tests, and some are bad on purpose.
#   - every file in .github/scripts/ that pantheon-scaffold does not render is a
#     <name>.sh directly in that folder, so the check above covers it, and has a
#     tests/shell/<name>.bats holding at least one test. The rendered ones are the
#     keys of `files` in .scaffold/manifest.json; they are tested upstream.
#
# A shell file elsewhere is linted but needs no test.
#
# Only tracked files count, so `git add` a new script and its test first. A check that
# cannot be made (a tool, the manifest or the files are missing) fails; it never passes.
#
# Kept by hand, not rendered by pantheon-scaffold. Works on bash 3.2 (macOS).
#
# Usage: check-shell-scripts.sh   (from anywhere in the repository)
# Needs: git, jq, shellcheck
# Exit:  0 clean, 1 a finding or a script without a test, 2 a check could not be made.

set -euo pipefail

manifest=".scaffold/manifest.json"
unset SHELLCHECK_OPTS # it could switch findings off

die() {
  echo "check-shell-scripts: $1" >&2
  exit 2
}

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
git ls-files -z -- '*.sh' '*.bash' '*.bats' ':(exclude,glob)crates/*/tests/golden-corpus/**' > "$list" || die "git ls-files failed"

files=()
while IFS= read -r -d '' file; do
  files+=("$file")
done < "$list"
[ "${#files[@]}" -gt 0 ] || die "found no shell files to check"

status=0

shellcheck -- "${files[@]}" || status=1

git ls-files -z -- .github/scripts > "$list" || die "git ls-files failed"

while IFS= read -r -d '' file; do
  rendered="$(jq --arg path "$file" '.files | has($path)' "$manifest")" || die "cannot look up $file in $manifest"
  [ "$rendered" != true ] || continue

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

[ "$status" -ne 0 ] || echo "check-shell-scripts: ${#files[@]} shell files pass."
exit "$status"
