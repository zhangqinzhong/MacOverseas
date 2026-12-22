#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)/.."
ROOT="$(cd "$ROOT" && pwd)"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Info.plist")"
OUT_DIR="${1:-$ROOT/dist/release-$VERSION}"
mkdir -p "$OUT_DIR"

STAGE="$(mktemp -d "${TMPDIR:-/tmp}/macoverseas-pkg.XXXXXX")"
MOUNT_DEVICE=""
cleanup() {
  if [[ -n "$MOUNT_DEVICE" ]]; then
    hdiutil detach "$MOUNT_DEVICE" -quiet || hdiutil detach "$MOUNT_DEVICE" -force -quiet || true
  fi
  rm -rf "$STAGE"
}
trap cleanup EXIT

APP_STAGE="$STAGE/Mac外区伴侣.app"
bash "$ROOT/build.sh" "$APP_STAGE"

DMG_NAME="MacOverseas-Clean-${VERSION}-macOS-Universal.dmg"
ZIP_NAME="MacOverseas-Clean-${VERSION}-macOS-Universal.zip"
SHA_NAME="MacOverseas-Clean-${VERSION}-SHA256.txt"
rm -f "$OUT_DIR/$DMG_NAME" "$OUT_DIR/$ZIP_NAME" "$OUT_DIR/$SHA_NAME"

# 1) Build Universal 2 ZIP
ditto -c -k --sequesterRsrc --keepParent "$APP_STAGE" "$OUT_DIR/$ZIP_NAME"

# 2) Build Universal 2 DMG with Applications symlink for drag-and-drop install
DMG_SRC="$STAGE/dmg-src"
RW_DMG="$STAGE/MacOverseas-rw.dmg"
VOLUME_NAME="Mac外区伴侣 纯净版"
mkdir -p "$DMG_SRC"
ditto "$APP_STAGE" "$DMG_SRC/Mac外区伴侣.app"
ln -s /Applications "$DMG_SRC/Applications"

hdiutil create \
  -srcfolder "$DMG_SRC" \
  -volname "$VOLUME_NAME" \
  -fs HFS+ \
  -format UDRW \
  -ov \
  "$RW_DMG" >/dev/null

if [[ "${SKIP_DMG_LAYOUT:-0}" -eq 0 ]]; then
  ATTACH_OUTPUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")"
  MOUNT_DEVICE="$(printf '%s\n' "$ATTACH_OUTPUT" | awk '/Apple_HFS/ {print $1; exit}')"
  MOUNT_PATH="$(printf '%s\n' "$ATTACH_OUTPUT" | awk '/Apple_HFS/ {sub(/^.*Apple_HFS[[:space:]]+/, ""); print; exit}')"
  if [[ -n "$MOUNT_DEVICE" && "$MOUNT_PATH" == /Volumes/* && -d "$MOUNT_PATH" ]]; then
    MOUNT_NAME="${MOUNT_PATH##*/}"
    if [[ -f "$ROOT/AppIcon.icns" ]]; then
      cp "$ROOT/AppIcon.icns" "$MOUNT_PATH/.VolumeIcon.icns"
      if command -v SetFile >/dev/null 2>&1; then
        SetFile -a C "$MOUNT_PATH" || true
      fi
    fi

    if osascript <<APPLESCRIPT >/dev/null 2>&1
tell application "Finder"
  tell disk "$MOUNT_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {180, 160, 740, 500}
    set theViewOptions to icon view options of container window
    set arrangement of theViewOptions to not arranged
    set icon size of theViewOptions to 108
    set text size of theViewOptions to 13
    set position of item "Mac外区伴侣.app" of container window to {155, 165}
    set position of item "Applications" of container window to {405, 165}
    update without registering applications
    delay 1
    close
  end tell
end tell
APPLESCRIPT
    then
      for _ in {1..20}; do
        [[ -f "$MOUNT_PATH/.DS_Store" ]] && break
        sleep 0.1
      done
    else
      echo "Note: skipped Finder DMG window layout (non-GUI session)."
    fi

    rm -rf "$MOUNT_PATH/.fseventsd" "$MOUNT_PATH/.Trashes"
    sync
    hdiutil detach "$MOUNT_DEVICE" -quiet
    MOUNT_DEVICE=""
  fi
fi

hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$OUT_DIR/$DMG_NAME" >/dev/null

# 3) Generate combined SHA-256 checksums
(cd "$OUT_DIR" && shasum -a 256 "$DMG_NAME" "$ZIP_NAME" > "$SHA_NAME")

echo "Packaged:"
echo "  DMG: $OUT_DIR/$DMG_NAME"
echo "  ZIP: $OUT_DIR/$ZIP_NAME"
cat "$OUT_DIR/$SHA_NAME"
