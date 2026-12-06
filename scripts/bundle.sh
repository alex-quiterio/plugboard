#!/usr/bin/env bash
# Builds build/Plugboard.app (release, ad-hoc signed).
# UNIVERSAL=1 builds for both Apple silicon and Intel.
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH_FLAGS=()
if [[ "${UNIVERSAL:-0}" == 1 ]]; then ARCH_FLAGS=(--arch arm64 --arch x86_64); fi
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)/Plugboard"

APP=build/Plugboard.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Plugboard"
cp Support/Info.plist "$APP/Contents/Info.plist"

if [[ ! -f Support/AppIcon.icns ]]; then
  swift scripts/make-icon.swift
  iconutil -c icns build/AppIcon.iconset -o Support/AppIcon.icns
fi
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Sign with $SIGN_IDENTITY, else a "Local Code Signing" certificate if this Mac has one, else ad-hoc.
# A stable identity keeps macOS permissions (Accessibility, Local Network, Keychain) across rebuilds.
IDENTITY="${SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]] && security find-identity -v -p codesigning 2>/dev/null | grep -q '"Local Code Signing"'; then
  IDENTITY="Local Code Signing"
fi
codesign --force --options runtime --sign "${IDENTITY:--}" "$APP"
echo "Built $APP"
