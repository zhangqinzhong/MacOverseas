#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
OUT_APP="${1:-$ROOT/dist/Mac外区伴侣.app}"
VENDOR_SRC="$ROOT/Vendor/enableMacosAI"
BUILD_TMP="$(mktemp -d)"
trap 'rm -rf "$BUILD_TMP"' EXIT

sha_file() {
  local h
  h="$(/usr/bin/shasum -a 256 < "$1")"
  printf '%s' "${h%% *}"
}

echo "[1/9] Syncing shared rules.json -> GeneratedRules.swift & docs/rules.generated.js..."
python3 "$ROOT/Tools/sync-rules.py"

echo "[2/9] Building Universal 2 MacLocationHelper & MacQwenBridgeHelper, pinning SHA-256 digests..."
SDK="$(xcrun --sdk macosx --show-sdk-path)"
for ARCH in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 -sdk "$SDK" -target "$ARCH-apple-macos13.0" \
    "$ROOT/Helper/LocationCore.swift" "$ROOT/Helper/main.swift" -o "$BUILD_TMP/helper-$ARCH"
done
HELPER_BIN="$BUILD_TMP/MacLocationHelper"
lipo -create "$BUILD_TMP/helper-arm64" "$BUILD_TMP/helper-x86_64" -output "$HELPER_BIN"
chmod 755 "$HELPER_BIN"
codesign --force --sign - --identifier com.chuupiaye.macoverseas.helper --options runtime "$HELPER_BIN"

HELPER_SHA="$(sha_file "$HELPER_BIN")"
HELPER_SIZE="$(/usr/bin/stat -f %z "$HELPER_BIN")"

echo "Building RegionSpoof.kext from vendored source..."
VENDOR_AI="$BUILD_TMP/enableMacosAI"
mkdir "$VENDOR_AI"
for item in install.sh region-kext-load.sh com.local.regionkext.plist pcc-diagnose.sh LICENSE NOTICE.txt; do
  test -f "$VENDOR_SRC/$item" && test ! -L "$VENDOR_SRC/$item" || exit 1
  cp "$VENDOR_SRC/$item" "$VENDOR_AI/"
done
bash "$ROOT/Tools/build-kext.sh" "$VENDOR_AI"
QWEN_HELPER_SOURCES=(
  "$ROOT/Helper/QwenBridgeProtocol.swift"
  "$ROOT/Helper/QwenBridgeLLM.swift"
  "$ROOT/Helper/QwenBridgeServer.swift"
  "$ROOT/Helper/QwenBridgeMain.swift"
)
QWEN_HELPER_FRAMEWORKS=(-framework Foundation -framework Network -framework Security -framework SystemConfiguration -framework ImageIO)
for ARCH in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 -parse-as-library -whole-module-optimization -sdk "$SDK" -target "$ARCH-apple-macos13.0" \
    "${QWEN_HELPER_FRAMEWORKS[@]}" "${QWEN_HELPER_SOURCES[@]}" -o "$BUILD_TMP/qwen-helper-$ARCH"
done
QWEN_HELPER_BIN="$BUILD_TMP/MacQwenBridgeHelper"
lipo -create "$BUILD_TMP/qwen-helper-arm64" "$BUILD_TMP/qwen-helper-x86_64" -output "$QWEN_HELPER_BIN"
chmod 755 "$QWEN_HELPER_BIN"
codesign --force --sign - --identifier com.chuupiaye.macoverseas.qwenbridge --options runtime "$QWEN_HELPER_BIN"

QWEN_HELPER_SHA="$(sha_file "$QWEN_HELPER_BIN")"
QWEN_HELPER_SIZE="$(/usr/bin/stat -f %z "$QWEN_HELPER_BIN")"

AI_INSTALL_SHA="$(sha_file "$VENDOR_AI/install.sh")"
AI_LOADER_SHA="$(sha_file "$VENDOR_AI/region-kext-load.sh")"
AI_PLIST_SHA="$(sha_file "$VENDOR_AI/com.local.regionkext.plist")"
AI_PCC_SHA="$(sha_file "$VENDOR_AI/pcc-diagnose.sh")"
AI_KEXT_BIN_SHA="$(sha_file "$VENDOR_AI/RegionSpoof.kext/Contents/MacOS/RegionSpoof")"
AI_KEXT_PLIST_SHA="$(sha_file "$VENDOR_AI/RegionSpoof.kext/Contents/Info.plist")"
AI_KEXT_CODERES_SHA="$(sha_file "$VENDOR_AI/RegionSpoof.kext/Contents/_CodeSignature/CodeResources")"

PINNED_SWIFT="$BUILD_TMP/PinnedAssets.swift"
cat > "$PINNED_SWIFT" <<EOF
// Auto-generated at build time by build.sh. Do not edit manually.
let expectedLocationHelperSHA256 = "$HELPER_SHA"
let expectedLocationHelperSize = $HELPER_SIZE
let expectedQwenBridgeHelperSHA256 = "$QWEN_HELPER_SHA"
let expectedQwenBridgeHelperSize = $QWEN_HELPER_SIZE
let expectedEnableAIInstallSHSHA256 = "$AI_INSTALL_SHA"
let expectedEnableAILoaderSHSHA256 = "$AI_LOADER_SHA"
let expectedEnableAIPlistSHA256 = "$AI_PLIST_SHA"
let expectedEnableAIPCCSHSHA256 = "$AI_PCC_SHA"
let expectedEnableAIKextBinSHA256 = "$AI_KEXT_BIN_SHA"
let expectedEnableAIKextPlistSHA256 = "$AI_KEXT_PLIST_SHA"
let expectedEnableAIKextCodeResSHA256 = "$AI_KEXT_CODERES_SHA"
EOF

CORE_SOURCES=(
  "$ROOT/Helper/QwenBridgeProtocol.swift"
  "$ROOT/Sources/Localization.swift"
  "$ROOT/Sources/GeneratedRules.swift"
  "$ROOT/Sources/CompanionCore.swift"
)
APP_SOURCES=(
  "$ROOT/Helper/QwenBridgeProtocol.swift"
  "$ROOT/Helper/QwenBridgeLLM.swift"
  "$ROOT/Sources/Localization.swift"
  "$ROOT/Sources/GeneratedRules.swift"
  "$ROOT/Sources/CompanionCore.swift"
  "$ROOT/Sources/NetworkProber.swift"
  "$PINNED_SWIFT"
  "$ROOT/Sources/BuiltInEngines.swift"
  "$ROOT/Sources/GlassUI.swift"
  "$ROOT/Sources/LaunchpadLogic.swift"
  "$ROOT/Sources/LaunchpadViews.swift"
  "$ROOT/Sources/main.swift"
)
FRAMEWORKS=(-framework AppKit -framework ApplicationServices -framework Foundation -framework IOKit -framework ImageIO -framework QuartzCore -framework SystemConfiguration -framework Security -framework CoreServices)

echo "[3/9] Running CompanionCore & Swift<->JS parity unit tests..."
swiftc -O -framework Foundation -framework IOKit -framework ImageIO -framework SystemConfiguration -framework Security -framework CoreServices -framework JavaScriptCore \
  "${CORE_SOURCES[@]}" "$ROOT/Tests/main.swift" -o "$BUILD_TMP/core-tests"
"$BUILD_TMP/core-tests" "$ROOT" -AppleLanguages '(zh-Hans)'

echo "[4/9] Running QwenBridge protocol, constrained CA & live loopback TLS tests (zero sudo)..."
swiftc -O -swift-version 5 -parse-as-library "${QWEN_HELPER_FRAMEWORKS[@]}" \
  "$ROOT/Helper/QwenBridgeProtocol.swift" \
  "$ROOT/Helper/QwenBridgeLLM.swift" \
  "$ROOT/Helper/QwenBridgeServer.swift" \
  "$ROOT/Tests/QwenBridgeTests.swift" -o "$BUILD_TMP/qwen-bridge-tests"
"$BUILD_TMP/qwen-bridge-tests"

echo "[5/9] Running official Launchpad UI & built-in engine tests (zero sudo)..."
{
  sed -n '/^func makeProbes(/,/^test(/{ /^test(/!p; }' "$ROOT/Tests/main.swift"
} | swiftc -O -parse-as-library -whole-module-optimization -module-name MacOverseas -D LAUNCHPAD_TEST "${FRAMEWORKS[@]}" \
  "${APP_SOURCES[@]}" "$ROOT/Tests/LaunchpadTests.swift" - -o "$BUILD_TMP/ui-tests"
"$BUILD_TMP/ui-tests" "$VENDOR_AI" "$QWEN_HELPER_BIN" -AppleLanguages '(zh-Hans)'

if [ ! -f "$ROOT/AppIcon.icns" ]; then
  echo "[6/9] Generating AppIcon.icns..."
  swift "$ROOT/Tools/make-icon.swift" "$ROOT/AppIcon.icns"
else
  echo "[6/9] Using existing AppIcon.icns"
fi

echo "[7/9] Compiling Universal 2 binaries (arm64 + x86_64)..."
BUILD_FLAGS=(-O -parse-as-library -whole-module-optimization -module-name MacOverseas "${FRAMEWORKS[@]}")
swiftc "${BUILD_FLAGS[@]}" -target arm64-apple-macos13.0 "${APP_SOURCES[@]}" -o "$BUILD_TMP/MacOverseas-arm64"
swiftc "${BUILD_FLAGS[@]}" -target x86_64-apple-macos13.0 "${APP_SOURCES[@]}" -o "$BUILD_TMP/MacOverseas-x86_64"
lipo -create -output "$BUILD_TMP/MacOverseas" "$BUILD_TMP/MacOverseas-arm64" "$BUILD_TMP/MacOverseas-x86_64"

echo "[8/9] Assembling all-in-one app bundle..."
STAGE_APP="$BUILD_TMP/Mac外区伴侣.app"
mkdir -p "$STAGE_APP/Contents/MacOS" "$STAGE_APP/Contents/Helpers" "$STAGE_APP/Contents/Resources/enableMacosAI"
cp "$BUILD_TMP/MacOverseas" "$STAGE_APP/Contents/MacOS/MacOverseas"
chmod 755 "$STAGE_APP/Contents/MacOS/MacOverseas"
cp "$HELPER_BIN" "$STAGE_APP/Contents/Helpers/MacLocationHelper"
chmod 755 "$STAGE_APP/Contents/Helpers/MacLocationHelper"
cp "$QWEN_HELPER_BIN" "$STAGE_APP/Contents/Helpers/MacQwenBridgeHelper"
chmod 755 "$STAGE_APP/Contents/Helpers/MacQwenBridgeHelper"
cp -R "$VENDOR_AI/." "$STAGE_APP/Contents/Resources/enableMacosAI/"
cp "$ROOT/Info.plist" "$STAGE_APP/Contents/Info.plist"
cp "$ROOT/AppIcon.icns" "$STAGE_APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/LICENSE" "$STAGE_APP/Contents/Resources/LICENSE"
cp "$ROOT/LICENSE-MIT.txt" "$STAGE_APP/Contents/Resources/LICENSE-MIT.txt"
cp "$ROOT/Helper/NOTICE-QwenBridge.txt" "$STAGE_APP/Contents/Resources/NOTICE-QwenBridge.txt"
cp "$ROOT/rules.json" "$STAGE_APP/Contents/Resources/rules.json"
cp "$ROOT/Resources/icon-multi-ai-bridge.png" "$STAGE_APP/Contents/Resources/icon-multi-ai-bridge.png"
cp -R "$ROOT/Resources/zh-Hans.lproj" "$STAGE_APP/Contents/Resources/zh-Hans.lproj"
cp -R "$ROOT/Resources/ja.lproj" "$STAGE_APP/Contents/Resources/ja.lproj"
cp -R "$ROOT/Resources/en.lproj" "$STAGE_APP/Contents/Resources/en.lproj"

echo "[9/9] Ad-hoc signing & verifying..."
codesign --force --sign - --entitlements "$ROOT/Entitlements.plist" "$STAGE_APP"
codesign --verify --deep --strict --all-architectures "$STAGE_APP"
codesign --verify --strict "$STAGE_APP/Contents/Resources/enableMacosAI/RegionSpoof.kext"
diff -qr "$VENDOR_AI" "$STAGE_APP/Contents/Resources/enableMacosAI"
[[ "$(sha_file "$STAGE_APP/Contents/Helpers/MacLocationHelper")" == "$HELPER_SHA" ]]
[[ "$(sha_file "$STAGE_APP/Contents/Helpers/MacQwenBridgeHelper")" == "$QWEN_HELPER_SHA" ]]

mkdir -p "$(dirname "$OUT_APP")"
rm -rf "$OUT_APP"
mv "$STAGE_APP" "$OUT_APP"
lipo -info "$OUT_APP/Contents/MacOS/MacOverseas"
echo "Built: $OUT_APP"
