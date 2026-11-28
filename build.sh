#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd)"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$project/Info.plist")"
destination="${1:-$project/outputs/Formula Hotlap Arcade $version.app}"
starter_destination="$(dirname "$destination")/Formula Hotlap Python Starter $version.zip"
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
cp -R "$project/Resources/PythonTrainingExample" "$bundle/Contents/Resources/"
starter="$bundle/Contents/Resources/Formula Hotlap Python Starter"
archive="$staging/Formula Hotlap Python Starter.zip"
mkdir "$starter"
cp "$project/Resources/PythonTrainingExample/"{README.md,PROTOCOL.md,protocol-v1.schema.json,protocol-v1.example.jsonl,module.json,train.py} "$starter/"
plutil -replace id -string python-hotlap-starter "$starter/module.json"
plutil -replace name -string 'Python · Starterpaket' "$starter/module.json"
plutil -convert json "$starter/module.json"
/usr/bin/ditto -c -k --norsrc --keepParent "$starter" "$archive"
if [[ -n "${FORMULA_HOTLAP_SHARED_DRIVERS_URL:-}" ]]; then
    plutil -insert SharedDriversURL -string "$FORMULA_HOTLAP_SHARED_DRIVERS_URL" "$bundle/Contents/Info.plist"
fi
swiftc -O -warnings-as-errors -module-cache-path "$module_cache" -target arm64-apple-macosx13.0 \
    "$project/Sources/Driving.swift" "$project/Sources/LapTrace.swift" \
    "$project/Tools/MaxPolicy.swift" "$project/Tools/MaxTrainer.swift" -o "$bundle/Contents/MacOS/MaxTrainer"
codesign --force --sign - "$bundle/Contents/MacOS/MaxTrainer"
swiftc -O -warnings-as-errors -module-cache-path "$module_cache" -target arm64-apple-macosx13.0 \
    "$project"/Sources/*.swift "$project/Tools/MaxPolicy.swift" -o "$bundle/Contents/MacOS/FormulaHotlap"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
mkdir -p "$(dirname "$destination")"
if [[ -e "$destination" ]]; then
    mv "$destination" "$staging/previous.app"
fi
mv "$archive" "$starter_destination"
mv "$bundle" "$destination"
printf '%s\n' "$destination"
