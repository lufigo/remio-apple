#!/bin/sh
# What release.yml builds, locally, before a tag is made, from a clean clone of a commit (default origin/main):
# the RemioCore tests and an unsigned Release archive of the Mac app. Signing and notarization run only on GitHub.
# The runner's Xcode can be older than the local one: run the mac-test workflow as well (no tag needed).
# Usage: Tools/preflight.sh [ref]
set -eu
repo="$(cd "$(dirname "$0")/.." && pwd)"
git -C "$repo" fetch -q origin
sha="$(git -C "$repo" rev-parse --verify "${1:-origin/main}^{commit}")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' INT TERM
step() { printf '\n=== %s\n' "$1"; }

step "clean clone of $sha"
git clone -q --no-checkout "$repo" "$tmp/src"
git -C "$tmp/src" checkout -q "$sha"
git -C "$tmp/src" submodule update -q --init
cd "$tmp/src"

step "Rust bridge (as on the runner)"
sh Tools/build-rust.sh

step "RemioCore tests"
(cd RemioCore && swift test)

step "Release archive of the Mac app (unsigned)"
xcodebuild archive -project Remio.xcodeproj -scheme Remio-DMG -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$tmp/Remio.xcarchive" -derivedDataPath "$tmp/dd" \
  CODE_SIGNING_ALLOWED=NO SPARKLE_PUBLIC_KEY=x \
  OTHER_SWIFT_FLAGS='$(inherited) -Xfrontend -warn-long-expression-type-checking=300' > "$tmp/xcodebuild.log" 2>&1 \
  || { grep -E 'error:|\*\* ' "$tmp/xcodebuild.log" | head -30; exit 1; }
# the older compiler on the runner gives up on slow expressions, so these are the ones to watch
grep -E 'took [0-9]+ms to type-check' "$tmp/xcodebuild.log" | sed "s|$tmp/src/||; s|/private||" | sort -u || true

step "PREFLIGHT PASSED for $sha"
