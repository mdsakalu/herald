#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
BUILD_ROOT="${PROJECT_DIR}/.build/universal"
ARM64_SCRATCH="${BUILD_ROOT}/arm64"
X86_64_SCRATCH="${BUILD_ROOT}/x86_64"
UNIVERSAL_BINARY="${BUILD_ROOT}/Herald"
TEMP_BINARY="${UNIVERSAL_BINARY}.tmp"

cd "$PROJECT_DIR"

echo "Building Herald for arm64..."
swift build -c release --product Herald --arch arm64 --scratch-path "$ARM64_SCRATCH"
ARM64_BIN_DIR=$(swift build -c release --product Herald --arch arm64 \
  --scratch-path "$ARM64_SCRATCH" --show-bin-path)

echo "Building Herald for x86_64..."
swift build -c release --product Herald --arch x86_64 --scratch-path "$X86_64_SCRATCH"
X86_64_BIN_DIR=$(swift build -c release --product Herald --arch x86_64 \
  --scratch-path "$X86_64_SCRATCH" --show-bin-path)

mkdir -p "$BUILD_ROOT"
rm -f "$TEMP_BINARY"
lipo -create \
  "$ARM64_BIN_DIR/Herald" \
  "$X86_64_BIN_DIR/Herald" \
  -output "$TEMP_BINARY"
codesign --force --sign - "$TEMP_BINARY"
lipo "$TEMP_BINARY" -verify_arch arm64 x86_64
codesign --verify --strict "$TEMP_BINARY"
mv -f "$TEMP_BINARY" "$UNIVERSAL_BINARY"

echo "Universal Herald binary created at: $UNIVERSAL_BINARY"
echo "Architectures: $(lipo -archs "$UNIVERSAL_BINARY")"
echo "Version: $("$UNIVERSAL_BINARY" --version)"
