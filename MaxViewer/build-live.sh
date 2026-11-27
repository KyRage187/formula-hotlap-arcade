#!/bin/bash
set -euo pipefail

viewer="$(cd "$(dirname "$0")" && pwd)"
project="$(dirname "$viewer")"
checkpoint="${1:-}"
destination="${2:-$project/outputs/Max Live.app}"
module_cache="$project/.build/modules"
mkdir -p "$module_cache"
staging="$(mktemp -d "$project/.build/max-live.XXXXXX")"
cleanup() {
    if [[ ! -e "$destination" && -e "$staging/previous.app" ]]; then
        mv "$staging/previous.app" "$destination" || return
    fi
    rm -rf "$staging"
}
trap cleanup EXIT

bundle="$staging/Max Live.app"
binary="$bundle/Contents/MacOS/MaxLive"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp "$viewer/Info.plist" "$bundle/Contents/Info.plist"
swiftc -O -warnings-as-errors -module-cache-path "$module_cache" -target arm64-apple-macosx13.0 \
    "$project/Sources/Driving.swift" "$project/Sources/LapTrace.swift" \
    "$project/Tools/MaxPolicy.swift" "$viewer/MaxLive.swift" -o "$binary"
if [[ -n "$checkpoint" ]]; then
    "$binary" --verify-model "$checkpoint" >&2
    cp "$checkpoint" "$bundle/Contents/Resources/max-model-v1.json"
fi
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"

mkdir -p "$(dirname "$destination")"
if [[ -e "$destination" ]]; then
    mv "$destination" "$staging/previous.app"
fi
mv "$bundle" "$destination"
printf '%s\n' "$destination"
