#!/bin/bash
set -euo pipefail

windows="$(cd -- "$(dirname -- "$0")/.." && pwd)"
macos="$(
  cd -- "${1:-$windows/../macOS}" &&
  pwd
)"
temporary="$(mktemp -d)"
trap 'rm -rf -- "$temporary"' EXIT
xcrun swiftc -O -whole-module-optimization \
  "$macos/Sources/SharkArtwork.swift" "$macos/Sources/SharkShapes.swift" \
  "$macos/Sources/SchoolSettings.swift" "$windows/tools/ExportMasks.swift" \
  -o "$temporary/ExportMasks"
"$temporary/ExportMasks" | gzip -n -9 > "$temporary/SharkMasks.bin.gz"
mv "$temporary/SharkMasks.bin.gz" "$windows/Assets/SharkMasks.bin.gz"
