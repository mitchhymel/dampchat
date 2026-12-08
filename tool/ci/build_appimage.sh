#!/usr/bin/env bash
# Packs the Linux release bundle into an AppImage.
#
#   bash tool/ci/build_appimage.sh <bundle dir> <output .AppImage>
#
# Run after `flutter build linux --release`; the bundle is
# build/linux/x64/release/bundle. Downloads appimagetool (pinned below)
# into build/ the first time. The AppImage holds the Flutter bundle only:
# GTK 3 and WebKitGTK 4.1 come from the system, as with the tar.gz.
set -euo pipefail

bundle=$1
out=$2
root=$(cd "$(dirname "$0")/../.." && pwd)
tool_version=1.9.0
tool="$root/build/appimagetool-$tool_version-x86_64.AppImage"
app_id=com.dampchat.dampchat

if [ ! -x "$tool" ]; then
  mkdir -p "$root/build"
  curl -fsSL -o "$tool" \
    "https://github.com/AppImage/appimagetool/releases/download/$tool_version/appimagetool-x86_64.AppImage"
  chmod +x "$tool"
fi

appdir=$(mktemp -d)
trap 'rm -rf "$appdir"' EXIT
cp -a "$bundle/." "$appdir/"
cp "$root/linux/packaging/AppRun" "$appdir/AppRun"
chmod +x "$appdir/AppRun"
cp "$root/linux/packaging/dampchat.png" "$appdir/$app_id.png"
ln -s "$app_id.png" "$appdir/.DirIcon"
cat > "$appdir/$app_id.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=dampchat
Comment=Matrix chat
Exec=dampchat %U
Icon=$app_id
Terminal=false
Categories=Network;InstantMessaging;Chat;
StartupWMClass=$app_id
DESKTOP

mkdir -p "$(dirname "$out")"
# Runners and containers often lack FUSE; unpack the tool instead.
APPIMAGE_EXTRACT_AND_RUN=1 ARCH=x86_64 "$tool" --no-appstream "$appdir" "$out"
chmod +x "$out"
echo "Built $out"
