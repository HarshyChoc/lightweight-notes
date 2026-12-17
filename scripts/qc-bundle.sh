#!/bin/bash
# Check the finished local bundle without opening it or touching the notes library.
set -euo pipefail

fail() {
    printf 'Bundle check failed: %s\n' "$*" >&2
    exit 1
}

[[ $# == 1 ]] || fail "Usage: $0 /path/to/Lightweight\ Notes.app"
bundle=${1%/}
plist="$bundle/Contents/Info.plist"
[[ -f "$plist" ]] || fail "Missing $plist"
/usr/bin/plutil -lint -- "$plist"

read_string() {
    /usr/bin/plutil -extract "$1" raw -expect string -- "$plist"
}

[[ $(read_string CFBundlePackageType) == APPL ]] || fail "Expected an application bundle"
identifier=$(read_string CFBundleIdentifier)
[[ -n $identifier && $identifier != com.apple.* ]] || fail "Expected a separate bundle identifier"
version=$(read_string CFBundleShortVersionString)
build=$(read_string CFBundleVersion)
[[ -n $version && -n $build ]] || fail "Missing version or build number"
executable=$(read_string CFBundleExecutable)
[[ -n $executable && $executable != */* ]] || fail "Invalid CFBundleExecutable"
binary="$bundle/Contents/MacOS/$executable"
[[ -f "$binary" && -x "$binary" ]] || fail "No executable at $binary"
host=$(/usr/bin/uname -m)
/usr/bin/lipo "$binary" -verify_arch "$host" || fail "Missing $host slice"

minimum=$(/usr/bin/xcrun vtool -arch "$host" -show-build "$binary" | /usr/bin/awk '$1 == "minos" {print $2}')
[[ -n $minimum ]] || fail "No deployment target in Mach-O"
current=$(/usr/bin/sw_vers -productVersion)
check_version() {
    /usr/bin/awk -v minimum="$1" -v current="$current" 'BEGIN {
        split(minimum, target, ".")
        split(current, installed, ".")
        for (i = 1; i <= 3; i++) {
            if (target[i] + 0 > installed[i] + 0) exit 1
            if (target[i] + 0 < installed[i] + 0) break
        }
    }' || fail "Requires macOS $1, this Mac runs $current"
}
check_version "$minimum"
if plist_minimum=$(read_string LSMinimumSystemVersion 2>/dev/null); then
    check_version "$plist_minimum"
fi
if icon=$(read_string CFBundleIconFile 2>/dev/null); then
    [[ -s "$bundle/Contents/Resources/${icon%.icns}.icns" ]] || fail "Missing icon $icon"
fi

# Flag accidental links to a developer's checkout, Swift SDK or package manager.
dependencies=$(/usr/bin/otool -arch "$host" -L "$binary" | /usr/bin/awk 'NR > 1 {print $1}')
while IFS= read -r dependency; do
    case "$dependency" in
        /usr/lib/*|/System/Library/*|@rpath/*|@executable_path/*|@loader_path/*) ;;
        *) fail "Unexpected dependency $dependency" ;;
    esac
done <<< "$dependencies"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$bundle"
signed_id=$(/usr/bin/codesign -d --verbose=2 "$bundle" 2>&1 | /usr/bin/awk -F= '$1 == "Identifier" {print $2}')
[[ $signed_id == "$identifier" ]] || fail "Signature ID differs from the bundle ID"
printf 'Verified %s %s (%s) for %s, deployment target %s, host %s\n' "$identifier" "$version" "$build" "$host" "$minimum" "$current"
