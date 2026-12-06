#!/usr/bin/env bash
# Builds Plugboard, installs it to ~/Applications and launches it.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/bundle.sh
pkill -x Plugboard 2>/dev/null || true
mkdir -p ~/Applications
rm -rf ~/Applications/Plugboard.app
cp -R build/Plugboard.app ~/Applications/
open ~/Applications/Plugboard.app
echo "Installed ~/Applications/Plugboard.app"
