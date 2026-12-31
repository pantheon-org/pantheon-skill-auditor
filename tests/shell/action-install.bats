#!/usr/bin/env bats
# Tests for .github/scripts/action-install.sh, the install step of action.yml.

# shellcheck disable=SC2016 # the stub bodies are literal on purpose

load test_helper

setup() {
  common_setup
  export RUNNER_TEMP="$BATS_TEST_TMPDIR/temp" GITHUB_PATH="$BATS_TEST_TMPDIR/path"
  export VERSION=1.2.3 SHA256="" DOWNLOAD_URL=""
  mkdir -p "$RUNNER_TEMP" "$STUBS/release/asset"
  : > "$GITHUB_PATH"
  printf '#!/bin/sh\necho "installed $1"\n' > "$STUBS/release/asset/pantheon-skill-auditor"
  chmod +x "$STUBS/release/asset/pantheon-skill-auditor"
  tar -cJf "$STUBS/release/tarball" -C "$STUBS/release" asset
  if command -v sha256sum > /dev/null; then DIGEST="$(sha256sum "$STUBS/release/tarball")"; else DIGEST="$(shasum -a 256 "$STUBS/release/tarball")"; fi
  DIGEST="${DIGEST%% *}"
  echo "$DIGEST *asset.tar.xz" > "$STUBS/release/digest"
  on Linux x86_64
  # Writes the tarball to the path after -o, or prints the digest for a .sha256 URL.
  stub curl 'case "$*" in
    *.sha256) cat "$STUB_DIR/release/digest" ;;
    *) while [ "$1" != -o ]; do shift; done; cp "$STUB_DIR/release/tarball" "$2" ;;
  esac'
}

# on <system> <machine>: what uname reports.
on() { stub uname "case \"\$1\" in -s) echo $1 ;; -m) echo $2 ;; esac"; }
install() { run bash "$SCRIPTS/action-install.sh"; }

@test "installs the release, checked against the published digest, and puts it on PATH" {
  install
  [ "$status" -eq 0 ]
  assert_output_has "installed version"
  assert_called "https://github.com/pantheon-org/pantheon-skill-auditor/releases/download/v1.2.3/pantheon-skill-auditor-x86_64-unknown-linux-gnu.tar.xz"
  [ -x "$(cat "$GITHUB_PATH")/pantheon-skill-auditor" ]
}

@test "picks the build for the runner" {
  local case system machine target
  for case in "Linux aarch64 aarch64-unknown-linux-gnu" "Darwin x86_64 x86_64-apple-darwin" "Darwin arm64 aarch64-apple-darwin"; do
    read -r system machine target <<< "$case"
    on "$system" "$machine"
    install
    [ "$status" -eq 0 ]
    assert_called "pantheon-skill-auditor-$target.tar.xz"
  done
}

@test "fails clearly on a platform with no build" {
  on MINGW64_NT x86_64
  install
  [ "$status" -eq 1 ]
  assert_output_has "no build for MINGW64_NT on x86_64"
  refute_called curl
}

@test "a pinned digest is used instead of the published one" {
  export SHA256="$DIGEST"
  install
  [ "$status" -eq 0 ]
  refute_called ".sha256"
}

@test "a wrong digest stops the install before anything is extracted" {
  export SHA256=0000
  install
  [ "$status" -eq 1 ]
  assert_output_has "expected 0000"
  [ ! -s "$GITHUB_PATH" ]
  [ ! -e "$RUNNER_TEMP/pantheon-skill-auditor/pantheon-skill-auditor" ]
}

@test "an empty published digest does not pass" {
  : > "$STUBS/release/digest"
  install
  [ "$status" -eq 1 ]
  assert_output_has "found none"
}

@test "download-url replaces the release URL" {
  export DOWNLOAD_URL=https://example.com/a.tar.xz VERSION=""
  install
  [ "$status" -eq 0 ]
  assert_called "https://example.com/a.tar.xz"
  refute_called "github.com"
}

@test "a missing release names its URL" {
  stub curl 'exit 22'
  install
  [ "$status" -eq 1 ]
  assert_output_has "Could not download https://github.com/"
}
