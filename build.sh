#!/bin/zsh
set -eu
cd "$(dirname "$0")"
root="${BUILD_ROOT:-.build}"
target="${DEST:-$root}/Duyum.app"
swift build -c release --scratch-path "$root"
mkdir -p "$target/Contents/"{MacOS,Resources} "$root/Duyum.iconset"
swift Tools/Icon.swift "$root/Duyum.iconset"
iconutil -c icns "$root/Duyum.iconset" -o "$target/Contents/Resources/Duyum.icns"
cp Tools/Info.plist "$target/Contents/Info.plist"
cp "$root/release/Duyum" "$target/Contents/MacOS/Duyum"
codesign --force --sign - "$target"
codesign --verify --strict "$target"
echo "$target"
