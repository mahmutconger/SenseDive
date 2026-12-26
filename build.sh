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
mkdir -p "$target/Contents/Resources/"{en,tr}.lproj
cp Tools/en.lproj/Localizable.strings "$target/Contents/Resources/en.lproj/"
# The code holds the Turkish texts, so each one is its own translation.
sed -E 's/^("[^"]+") = ".*";$/\1 = \1;/' Tools/en.lproj/Localizable.strings > "$target/Contents/Resources/tr.lproj/Localizable.strings"
plutil -lint -s "$target/Contents/Resources/"*.lproj/Localizable.strings
cp "$root/release/SenseDive" "$target/Contents/MacOS/SenseDive"
codesign --force --sign - "$target"
codesign --verify --strict "$target"
echo "$target"
