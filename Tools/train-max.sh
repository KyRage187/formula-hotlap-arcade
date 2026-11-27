#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")/.." && pwd)"
build="$project/.build/max-trainer"
mkdir -p "$build/modules"
swiftc -O -warnings-as-errors -module-cache-path "$build/modules" \
    "$project/Sources/Driving.swift" "$project/Sources/LapTrace.swift" \
    "$project/Tools/MaxPolicy.swift" "$project/Tools/MaxTrainer.swift" \
    -o "$build/train-max"
exec "$build/train-max" --output "$project/outputs/max-training" "$@"
