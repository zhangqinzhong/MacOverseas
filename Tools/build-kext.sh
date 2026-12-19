#!/bin/bash
# Build only. Never install, load, or modify a system extension here.
# Adapted from enableMacosAI/BUILD.md (Apache-2.0, see Vendor/enableMacosAI/NOTICE.txt).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/Vendor/enableMacosAI/src"
OUT="${1:?Pass an empty staging directory for the extension}"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
KH="$SDK/System/Library/Frameworks/Kernel.framework/Headers"
test -f "$KH/IOKit/IOService.h" || { echo "Missing macOS SDK kernel headers" >&2; exit 1; }
BUNDLE="$OUT/RegionSpoof.kext"
test ! -e "$BUNDLE" || { echo "Refusing to reuse a prebuilt extension" >&2; exit 1; }
mkdir -p "$BUNDLE/Contents/MacOS"
OBJ="$(mktemp -d)"
trap 'rm -rf "$OBJ"' EXIT
KFLAGS=(-arch arm64e -isysroot "$SDK" -I"$KH" -DKERNEL -DKERNEL_PRIVATE -DAPPLE -fno-builtin -fno-common -mkernel -O2)
xcrun clang++ "${KFLAGS[@]}" -DDRIVER_PRIVATE -DNeXT -fapple-kext -std=c++17 -fno-rtti -fno-exceptions -fno-stack-protector \
    -c "$SRC/RegionSpoof.cpp" -o "$OBJ/RegionSpoof.o"
xcrun clang "${KFLAGS[@]}" -c "$SRC/kmod_info.c" -o "$OBJ/kmod_info.o"
xcrun clang++ -arch arm64e -isysroot "$SDK" -nostdlib -fapple-kext -Xlinker -kext \
    -lkmod -lkmodc++ -lcc_kext -o "$BUNDLE/Contents/MacOS/RegionSpoof" "$OBJ/RegionSpoof.o" "$OBJ/kmod_info.o"
cp "$SRC/Info.plist" "$BUNDLE/Contents/Info.plist"
codesign --force --sign - "$BUNDLE"
codesign --verify --strict "$BUNDLE"
