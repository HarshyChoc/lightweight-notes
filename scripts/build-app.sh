#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
config=${1:-release}
case "$config" in debug|release) ;; *) echo "Usage: $0 [debug|release]" >&2; exit 2;; esac
app="$PWD/dist/Lightweight Notes.app"
mkdir -p .build
swift build --configuration "$config"
bin=$(swift build --configuration "$config" --show-bin-path)
if [[ ! -s Resources/AppIcon.icns || scripts/icon.swift -nt Resources/AppIcon.icns ]]; then
    swift scripts/icon.swift .build/AppIcon.iconset
    iconutil --convert icns .build/AppIcon.iconset --output Resources/AppIcon.icns
fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin/LightweightNotes" "$app/Contents/MacOS/LightweightNotes"
install -m 644 Resources/AppIcon.icns "$app/Contents/Resources/"
install -m 644 Resources/Info.plist "$app/Contents/"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
printf '%s\n' "$app"
