#!/usr/bin/env bash
# Builds a universal Plugboard.app, zips it and publishes a GitHub release.
# The download page links to releases/latest/download/Plugboard.zip, so the
# asset name must stay "Plugboard.zip".
#   ./scripts/release.sh          # tag from Info.plist, e.g. v1.0
#   ./scripts/release.sh --draft  # extra flags go to `gh release create`
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Support/Info.plist)
TAG="v$VERSION"

UNIVERSAL=1 ./scripts/bundle.sh
rm -f build/Plugboard.zip
ditto -c -k --keepParent build/Plugboard.app build/Plugboard.zip
echo "Zipped build/Plugboard.zip ($(du -h build/Plugboard.zip | cut -f1))"

gh release create "$TAG" build/Plugboard.zip \
  --title "Plugboard $VERSION" \
  --notes "Download **Plugboard.zip**, unzip it and drag Plugboard to Applications. Needs macOS 14 or later, Apple silicon or Intel. See the README for the first-launch steps." \
  "$@"
