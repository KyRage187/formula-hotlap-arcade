#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd)"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$project/Info.plist")"
destination="${1:-$project/outputs/Formula Hotlap Arcade $version.app}"
module_cache="$project/.build/modules"
mkdir -p "$module_cache"
staging="$(mktemp -d "$project/.build/bundle.XXXXXX")"
cleanup() {
    if [[ ! -e "$destination" && -e "$staging/previous.app" ]]; then
        mv "$staging/previous.app" "$destination" || return
    fi
    rm -rf "$staging"
}
trap cleanup EXIT
bundle="$staging/Formula Hotlap.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp "$project/Info.plist" "$bundle/Contents/Info.plist"
cp -R "$project/Resources/Drivers" "$bundle/Contents/Resources/Drivers"
cp "$project/Resources/max-training-seed-v1.json" "$bundle/Contents/Resources/"
swiftc -O -warnings-as-errors -module-cache-path "$module_cache" -target arm64-apple-macosx13.0 \
    "$project/Sources/Driving.swift" "$project/Sources/LapTrace.swift" \
    "$project/Tools/MaxPolicy.swift" "$project/Tools/MaxTrainer.swift" -o "$bundle/Contents/MacOS/MaxTrainer"
codesign --force --sign - "$bundle/Contents/MacOS/MaxTrainer"
swiftc -O -warnings-as-errors -module-cache-path "$module_cache" -target arm64-apple-macosx13.0 \
    "$project"/Sources/*.swift -o "$bundle/Contents/MacOS/FormulaHotlap"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
mkdir -p "$(dirname "$destination")"
if [[ -e "$destination" ]]; then
    mv "$destination" "$staging/previous.app"
fi
mv "$bundle" "$destination"
printf '%s\n' "$destination"
