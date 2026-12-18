#!/usr/bin/env bash
# Builds Flowlet and installs it to /Applications (a stable path, needed for "Open at login").
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh
# A focus session in strict mode keeps Flowlet alive; stop the guard so it doesn't reopen the old copy mid-install.
launchctl bootout "gui/$(id -u)/dev.flowlet.guard" 2>/dev/null || true
pkill -x Flowlet 2>/dev/null || true
sleep 1
rm -rf /Applications/Flowlet.app
ditto --norsrc --noextattr build/Flowlet.app /Applications/Flowlet.app
# Only the installed copy should exist, so Spotlight and flowlet:// links never open a second Flowlet.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -u build/Flowlet.app 2>/dev/null || true
rm -rf build/Flowlet.app
"$LSREGISTER" -f /Applications/Flowlet.app 2>/dev/null || true
echo "Installed /Applications/Flowlet.app"
open /Applications/Flowlet.app
