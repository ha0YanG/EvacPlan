#!/bin/bash
set -euo pipefail

project_dir="$(cd -- "$(dirname -- "$0")" && pwd)"
app_dir="${1:-"$project_dir/安疏图.app"}"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
app_dir="$(cd -- "$app_dir" && pwd)"
sdk_path="$(xcrun --sdk macosx --show-sdk-path)"
cache_dir="$(mktemp -d)"
trap 'rm -rf -- "$cache_dir"' EXIT
sources=("$project_dir"/Sources/EvacSketch/*.swift)
for architecture in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -target "$architecture-apple-macosx14.0" \
        -sdk "$sdk_path" -module-cache-path "$cache_dir" \
        -parse-as-library -O -module-name EvacSketch \
        "${sources[@]}" -o "$cache_dir/EvacSketch-$architecture"
done
xcrun lipo -create "$cache_dir/EvacSketch-arm64" "$cache_dir/EvacSketch-x86_64" \
    -output "$app_dir/Contents/MacOS/EvacSketch"
cp "$project_dir/Info.plist" "$app_dir/Contents/Info.plist"
cp "$project_dir/Sources/EvacSketch/Resources/AppIcon.icns" "$app_dir/Contents/Resources/AppIcon.icns"
ditto "$project_dir/Sources/EvacSketch/Resources/SafetySigns" "$app_dir/Contents/Resources/SafetySigns"
/usr/bin/codesign --force --sign - "$app_dir"
/usr/bin/codesign --verify --strict "$app_dir"
