#!/bin/bash
# Membuat "CCTV Viewer.app" dari kode sumber.
# Butuh macOS 13+ dan Xcode Command Line Tools:  xcode-select --install
#
#   ./scripts/build-app.sh            -> dist/CCTV Viewer.app (untuk Mac ini)
#   UNIVERSAL=1 ./scripts/build-app.sh -> Intel + Apple Silicon (butuh Xcode lengkap)
#   DMG=1 ./scripts/build-app.sh       -> juga membuat dist/CCTV-Viewer.dmg
set -euo pipefail

cd "$(dirname "$0")/.."
APP_NAME="CCTV Viewer"
DIST="dist"
APP="$DIST/$APP_NAME.app"

if ! command -v swift >/dev/null 2>&1; then
  echo "Swift belum terpasang. Jalankan: xcode-select --install" >&2
  exit 1
fi

ARCH_FLAGS=()
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

echo "==> Compile (release)"
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

echo "==> Membuat $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/CCTVViewer" "$APP/Contents/MacOS/CCTVViewer"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ -n "${VERSION:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi

# Tanda tangan ad-hoc supaya macOS mau menjalankan aplikasi di Mac ini.
codesign --force --deep --sign - "$APP"

if [[ "${DMG:-0}" == "1" ]]; then
  echo "==> Membuat DMG"
  STAGE="$(mktemp -d)"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  rm -f "$DIST/CCTV-Viewer.dmg"
  hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DIST/CCTV-Viewer.dmg" >/dev/null
  rm -rf "$STAGE"
fi

echo
echo "Selesai: $APP"
echo "Pindahkan ke folder Applications:  cp -R \"$APP\" /Applications/"
