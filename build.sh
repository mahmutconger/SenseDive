#!/bin/zsh
set -eu
cd "$(dirname "$0")"
root="${BUILD_ROOT:-.build}"
target="${DEST:-$root}/SenseDive.app"
swift build -c release --scratch-path "$root"
mkdir -p "$target/Contents/"{MacOS,Resources} "$root/SenseDive.iconset"
swift Tools/Icon.swift "$root/SenseDive.iconset"
iconutil -c icns "$root/SenseDive.iconset" -o "$target/Contents/Resources/SenseDive.icns"
cp Tools/Info.plist "$target/Contents/Info.plist"
cp "$root/release/SenseDive" "$target/Contents/MacOS/SenseDive"
codesign --force --sign - "$target"
codesign --verify --strict "$target"
echo "$target"
