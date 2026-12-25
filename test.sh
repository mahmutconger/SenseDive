#!/bin/zsh
set -eu
cd "$(dirname "$0")"
dev="$(xcode-select -p)"
args=()
if [[ -d "$dev/Library/Developer/Frameworks/Testing.framework" ]]; then
    fw="$dev/Library/Developer/Frameworks"
    args+=(-Xswiftc -F -Xswiftc "$fw" -Xlinker -F -Xlinker "$fw" -Xlinker -rpath -Xlinker "$fw" -Xlinker -rpath -Xlinker "$dev/Library/Developer/usr/lib")
fi
swift test --scratch-path "${BUILD_ROOT:-.build}" "${args[@]}"
