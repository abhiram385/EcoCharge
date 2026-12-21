#!/bin/bash
# Starts the emulated phone and the EcoCharge demo server. Ctrl+C stops the server.
[ -f "$HOME/dev-tools/env.sh" ] && source "$HOME/dev-tools/env.sh"
if ! adb devices | grep -q '^emulator-'; then
  nohup "$ANDROID_HOME/emulator/emulator" -avd ecocharge > /dev/null 2>&1 &
fi
here="$(cd "$(dirname "$0")" && pwd)"
[ -d "$here/../../backend/node_modules/embedded-postgres" ] || (cd "$here/../../backend" && npm ci)
exec node "$here/demo.js"
