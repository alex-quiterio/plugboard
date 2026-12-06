#!/usr/bin/env bash
# Quits Plugboard and removes it from ~/Applications.
# Your plug list (with the local keys) stays in ~/Library/Application Support/Plugboard; pass --all to remove it too.
set -euo pipefail
pkill -x Plugboard 2>/dev/null || true
rm -rf ~/Applications/Plugboard.app
if [[ "${1:-}" == "--all" ]]; then rm -rf ~/Library/Application\ Support/Plugboard; echo "Removed the plug list"; fi
echo "Uninstalled Plugboard"
