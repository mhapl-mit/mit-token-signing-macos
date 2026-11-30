#!/bin/sh
# Builds the Safari part of the macOS package into an install root (host-osx/Makefile calls it
# after the native host). Needs only the Command Line Tools (clang), no Xcode project:
#
#   <root>/Applications/MIT Token Signing.app                  app with the Safari extension
#   <root>/Library/Application Support/MIT Token Signing/token-signing-bridge
#   <root>/Library/LaunchAgents/cz.mit.consulting.tokensigning.bridge.plist
#
# Usage: SAFARI_SIGN="Developer ID Application: ..." sh host-safari/build.sh <root> [build number]
# Without SAFARI_SIGN it signs ad hoc for local tests: Safari then needs Develop → Allow Unsigned
# Extensions and the bridge accepts any caller.
set -e
cd "$(dirname "$0")"
DEST="${1:?install root}"
BUILD="${2:-0}"
SIGN="${SAFARI_SIGN:--}"
VERSION=$(sed -nE 's/^(MAJOR|MINOR|RELEASE)_VERSION=//p' ../VERSION.mk | paste -sd. -)
APP="$DEST/Applications/MIT Token Signing.app"
APPEX="$APP/Contents/PlugIns/TokenSigningExtension.appex"
SUPPORT="$DEST/Library/Application Support/MIT Token Signing"
CFLAGS="-fobjc-arc -O2 -Wall -Werror -mmacosx-version-min=11.0 -arch x86_64 -arch arm64 -IShared"
if [ "$SIGN" = "-" ]; then
    CFLAGS="$CFLAGS -DMIT_ANY_CALLER"
    echo "Safari: signed ad hoc, for local tests only"
fi
sign() {
    if [ "$SIGN" = "-" ]; then
        codesign --force -s - "$@"
    else
        codesign --force --timestamp --options=runtime -s "$SIGN" "$@"
    fi
}

rm -rf "$APP" "$SUPPORT/token-signing-bridge"
mkdir -p "$APP/Contents/MacOS" "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources" "$SUPPORT" "$DEST/Library/LaunchAgents"

clang $CFLAGS -framework Cocoa -framework SafariServices App/main.m \
    -o "$APP/Contents/MacOS/MIT Token Signing"
clang $CFLAGS -framework Foundation -framework Security Bridge/bridge.m Shared/HostSession.m \
    -o "$SUPPORT/token-signing-bridge"
clang $CFLAGS -fapplication-extension -e _NSExtensionMain -framework Foundation -framework SafariServices \
    Extension/SafariWebExtensionHandler.m -o "$APPEX/Contents/MacOS/TokenSigningExtension"

sed -e "s/@VERSION@/$VERSION/" -e "s/@BUILD@/$BUILD/" App/Info.plist > "$APP/Contents/Info.plist"
sed -e "s/@VERSION@/$VERSION/" -e "s/@BUILD@/$BUILD/" Extension/Info.plist > "$APPEX/Contents/Info.plist"
cp cz.mit.consulting.tokensigning.bridge.plist "$DEST/Library/LaunchAgents/"
chmod 644 "$DEST/Library/LaunchAgents/cz.mit.consulting.tokensigning.bridge.plist"
chmod 755 scripts/postinstall

# The web extension: the Chrome one without "key", with a toolbar button (Safari asks there for
# access to the page) and the port emulated over sendNativeMessage
RES="$APPEX/Contents/Resources"
cp -R ../extension/_locales ../extension/*.png ../extension/content.js ../extension/page.js "$RES/"
python3 -I - ../extension/manifest.json "$RES/manifest.json" <<'EOF'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
m.pop("key", None)
m["action"] = {"default_title": "MIT Token Signing", "default_icon": m["icons"]}
json.dump(m, open(sys.argv[2], "w", encoding="utf-8"), ensure_ascii=False, indent=2)
EOF
{ cat safari-native.js; sed 's/chrome\.runtime\.connectNative(/safariConnectNative(/' ../extension/background.js; } \
    > "$RES/background.js"
grep -q "safariConnectNative(NATIVE_HOST)" "$RES/background.js"

sign --entitlements Extension/entitlements.plist "$APPEX"
sign "$SUPPORT/token-signing-bridge"
sign "$APP"
codesign --verify --deep --strict "$APP"
codesign --verify --strict "$SUPPORT/token-signing-bridge"
echo "Built Safari app and bridge $VERSION.$BUILD into $DEST"
