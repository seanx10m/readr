#!/usr/bin/env bash
# Builds build/Readr.app from source (Xcode or the Command Line Tools).
#   ./build.sh            release build
#   ./build.sh --install  also install to ~/Applications and relaunch
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

APP="build/Readr.app"

echo "-> Compiling..."
swift build -c release --product Readr
BIN="$(swift build -c release --show-bin-path)/Readr"

echo "-> Assembling ${APP}..."
rm -rf "${APP:?}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "$BIN" "${APP}/Contents/MacOS/Readr"
cp Info.plist "${APP}/Contents/Info.plist"
swift scripts/create_icon.swift build/Readr.iconset
iconutil -c icns build/Readr.iconset -o "${APP}/Contents/Resources/AppIcon.icns"
rm -rf build/Readr.iconset

# Sign so macOS remembers the Accessibility and Screen Recording grants. A real
# identity keeps them across rebuilds; ad-hoc signing resets them every build.
# Override with READR_SIGN_ID="<identity name or SHA-1>".
SIGN_ID="${READR_SIGN_ID:-}"
if [ -z "$SIGN_ID" ]; then
    # First valid identity, by SHA-1 (names can repeat, and revoked certs still list).
    SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | grep -v REVOKED | awk '/"/ {print $2; exit}')"
fi
if [ -n "$SIGN_ID" ]; then
    codesign --force --sign "$SIGN_ID" "$APP"
    echo "-> Signed with ${SIGN_ID}"
else
    codesign --force --sign - "$APP"
    echo "-> Ad-hoc signed: permission grants reset on every rebuild"
fi
echo "Built ${APP}"

if [ "${1:-}" = "--install" ]; then
    DEST="$HOME/Applications/Readr.app"
    # Quit the running copy by bundle id (never by process-name pattern).
    osascript -e 'tell application id "com.seanmuse.readr" to quit' >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        osascript -e 'application id "com.seanmuse.readr" is running' 2>/dev/null | grep -q true || break
        sleep 0.3
    done
    mkdir -p "$HOME/Applications"
    rm -rf "${DEST:?}"
    cp -R "$APP" "$DEST"
    open "$DEST"
    echo "Installed and launched ${DEST}"
fi
