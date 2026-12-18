#!/usr/bin/env bash
# Builds Flowlet and installs it to /Applications (a stable path, needed for "Open at login").
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh
pkill -x Flowlet 2>/dev/null || true
sleep 1
rm -rf /Applications/Flowlet.app
ditto --norsrc --noextattr build/Flowlet.app /Applications/Flowlet.app
echo "Installed /Applications/Flowlet.app"
open /Applications/Flowlet.app
