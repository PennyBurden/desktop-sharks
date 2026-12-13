#!/bin/bash
set -euo pipefail

project_dir="$(cd -- "$(dirname -- "$0")" && pwd)"
destination="${1:-$project_dir/build/桌面鲨鱼.app}"
mkdir -p -- "$(dirname -- "$destination")"
destination="$(cd -- "$(dirname -- "$destination")" && pwd)/$(basename -- "$destination")"

if [[ -e "$destination" || -L "$destination" ]]; then
    existing_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$destination/Contents/Info.plist" 2>/dev/null || true)"
    if [[ -L "$destination" || "$existing_id" != "local.desktop-sharks.ascii" ]]; then
        printf '目标位置已被其他文件占用\n%s\n' "$destination" >&2
        exit 1
    fi
fi

stage="$(mktemp -d "$(dirname -- "$destination")/.desktop-sharks.XXXXXXXX")"
cleanup() {
    if [[ -d "$stage/previous.app" && ! -e "$destination" ]]; then
        mv -- "$stage/previous.app" "$destination"
    fi
    rm -rf -- "$stage"
}
trap cleanup EXIT

bundle="$stage/桌面鲨鱼.app"
mkdir -p -- "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp -- "$project_dir/Info.plist" "$bundle/Contents/Info.plist"
cp -- "$project_dir/Resources/AppIcon.icns" "$bundle/Contents/Resources/AppIcon.icns"

for arch in arm64 x86_64; do
    xcrun swiftc -O -whole-module-optimization -swift-version 5 -target "$arch-apple-macosx13.0" \
        "$project_dir"/Sources/*.swift -o "$stage/DesktopSharks-$arch"
done
xcrun lipo -create "$stage/DesktopSharks-arm64" "$stage/DesktopSharks-x86_64" \
    -output "$bundle/Contents/MacOS/DesktopSharks"
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --strict "$bundle"

if [[ -e "$destination" ]]; then
    mv -- "$destination" "$stage/previous.app"
fi
mv -- "$bundle" "$destination"
printf '%s\n' "$destination"
