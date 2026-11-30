#!/bin/sh
# Removes MIT Token Signing from the Mac: the native host, the Safari app with the extension, the
# bridge agent and the native messaging manifests of Chrome, Edge and Chromium. The card drivers
# and the browser extensions installed from the stores stay.
#
# The install guide shows: curl -fsSL https://repos.mit-consulting.cz/token-sign/uninstall.sh | sh
# (or run sh uninstall.sh). Asks for the Mac password (sudo).
LABEL=cz.mit.consulting.tokensigning.bridge
HOST=cz.mit.consulting
APP="/Applications/MIT Token Signing.app"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

echo "Odinstalace MIT Token Signing, zadejte heslo k Macu:"
sudo -v || exit 1

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
# the agent of the Safari spike (only on test Macs)
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
[ -d "$APP" ] && "$LSREGISTER" -u "$APP" 2>/dev/null
sudo pkill -f "MIT Token Signing/token-signing-bridge" 2>/dev/null
sudo pkill -f "MIT Token Signing/chrome-token-signing.app" 2>/dev/null
sudo rm -rf "$APP" "/Library/Application Support/MIT Token Signing" "/Library/LaunchAgents/$LABEL.plist" \
    "/Library/Google/Chrome/NativeMessagingHosts/$HOST.json" \
    "/Library/Microsoft/Edge/NativeMessagingHosts/$HOST.json" \
    "/Library/Application Support/Chromium/NativeMessagingHosts/$HOST.json"
sudo pkgutil --forget cz.mit-consulting.token-signing >/dev/null 2>&1

echo "MIT Token Signing je odinstalovaný. Rozšíření MIT Token Signing zmizí ze Safari po jeho restartu."
