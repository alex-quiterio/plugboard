#!/usr/bin/env bash
# Quits Plugboard and removes it from ~/Applications.
# Your plug list and saved Tuya project stay; pass --all to remove them too (and the Secret from the Keychain).
set -euo pipefail
pkill -x Plugboard 2>/dev/null || true
rm -rf ~/Applications/Plugboard.app
if [[ "${1:-}" == "--all" ]]; then
  rm -rf ~/Library/Application\ Support/Plugboard
  security delete-generic-password -s "Plugboard Tuya cloud" >/dev/null 2>&1 || true
  echo "Removed the plug list and the saved Tuya project"
fi
echo "Uninstalled Plugboard"
