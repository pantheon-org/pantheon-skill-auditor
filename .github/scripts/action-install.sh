#!/usr/bin/env bash
#
# action-install.sh
#
# Downloads a pantheon-skill-auditor release for this runner, checks it against a
# SHA-256 and puts it on PATH for the following steps. The first step of action.yml.
#
# Works on bash 3.2 (macOS).
#
# Env:   VERSION (without the leading v), SHA256 (expected digest of the tarball; when
#        empty, the digest published beside the asset), DOWNLOAD_URL (overrides the
#        release URL), RUNNER_TEMP, GITHUB_PATH
# Needs: curl, tar, sha256sum or shasum
# Exit:  0 installed, 1 anything else

set -euo pipefail

die() {
  echo "::error::$1" >&2
  exit 1
}

system="$(uname -s)"
machine="$(uname -m)"
case "$system/$machine" in
  Linux/x86_64) target="x86_64-unknown-linux-gnu" ;;
  Linux/aarch64 | Linux/arm64) target="aarch64-unknown-linux-gnu" ;;
  Darwin/x86_64) target="x86_64-apple-darwin" ;;
  Darwin/arm64) target="aarch64-apple-darwin" ;;
  *) die "pantheon-skill-auditor has no build for $system on $machine. Run this job on a Linux or macOS runner." ;;
esac

[ -n "${VERSION:-}" ] || [ -n "${DOWNLOAD_URL:-}" ] || die "Set the action's version input."

asset="pantheon-skill-auditor-$target.tar.xz"
url="${DOWNLOAD_URL:-https://github.com/pantheon-org/pantheon-skill-auditor/releases/download/v$VERSION/$asset}"
dir="$RUNNER_TEMP/pantheon-skill-auditor"
mkdir -p "$dir"

curl -fsSL --retry 3 -o "$dir/$asset" "$url" || die "Could not download $url."

expected="${SHA256:-}"
if [ -z "$expected" ]; then
  expected="$(curl -fsSL --retry 3 "$url.sha256" | awk 'NR == 1 { print $1 }')" || die "Could not download $url.sha256."
fi
if command -v sha256sum > /dev/null; then
  actual="$(sha256sum "$dir/$asset")"
else
  actual="$(shasum -a 256 "$dir/$asset")"
fi
actual="${actual%% *}"
if [ -z "$expected" ] || [ "$actual" != "$expected" ]; then
  die "The SHA-256 of $asset is $actual, expected ${expected:-a digest, but found none}. A pinned sha256 belongs to one version and one platform."
fi

tar -xJf "$dir/$asset" -C "$dir" --strip-components=1
[ -x "$dir/pantheon-skill-auditor" ] || die "$asset holds no pantheon-skill-auditor binary."
echo "$dir" >> "$GITHUB_PATH"
"$dir/pantheon-skill-auditor" version
