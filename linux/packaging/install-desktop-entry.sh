#!/bin/sh
# Adds dampchat to the application menu, so docks and taskbars can pin it
# and show its unread count (they find the running app by this file).
# Run it from the unpacked bundle: ./install-desktop-entry.sh
set -e
here=$(cd "$(dirname "$0")" && pwd)
apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
icons="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/512x512/apps"
mkdir -p "$apps" "$icons"
cp "$here/dampchat.png" "$icons/com.dampchat.dampchat.png"
cat > "$apps/com.dampchat.dampchat.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=dampchat
Comment=Matrix chat
Exec="$here/dampchat" %U
Icon=com.dampchat.dampchat
Terminal=false
Categories=Network;InstantMessaging;Chat;
StartupWMClass=com.dampchat.dampchat
DESKTOP
update-desktop-database "$apps" 2>/dev/null || true
echo "Installed $apps/com.dampchat.dampchat.desktop"
