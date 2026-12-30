#!/bin/sh
# Assemble a relocatable, ad hoc signed app for local use on this Mac.
set -eu

engine=${1:-/Applications/RustyClipper.app}
engine=$(cd "$engine/Contents" && pwd)
for tool in MacOS/rustyclipper Helpers/MediaWorker; do
    test -x "$engine/$tool" || { echo "Missing $engine/$tool" >&2; exit 1; }
done
cd "$(dirname "$0")/.."
mkdir -p build
blood build bloodyclipper.main -o build/bloodyclipper
stage=$(mktemp -d "$PWD/build/package.XXXXXXXX")
app="$stage/BloodyClipper.app"
contents="$app/Contents"
resources="$contents/Resources"
mkdir -p "$contents/MacOS" "$contents/Helpers" "$resources"
cp macos/Info.plist "$contents/"
plutil -lint "$contents/Info.plist"
cp build/bloodyclipper "$contents/MacOS/BloodyClipper"
cp "$engine/MacOS/rustyclipper" "$contents/MacOS/"
cp "$engine/Helpers/MediaWorker" "$contents/Helpers/"
cp BLOOD-LICENSE.txt "$resources/"
for notice in "$engine"/Resources/*LICENSE* "$engine"/Resources/*NOTICE*; do
    if test -f "$notice"; then cp "$notice" "$resources/"; fi
done
blood_root=${BLOOD_ROOT:-"$HOME/.blood/toolchains/v0.0.19"}
for notice in THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt; do
    cp "$blood_root/$notice" "$resources/"
done
swift -module-cache-path "$PWD/build/SwiftCache" macos/icon.swift "$stage/BloodyClipper.iconset"
iconutil -c icns "$stage/BloodyClipper.iconset" -o "$resources/BloodyClipper.icns"
for tool in "$contents/Helpers/MediaWorker" "$contents/MacOS/rustyclipper" "$app"; do
    codesign --force --sign - --timestamp=none "$tool"
done
codesign --verify --strict --deep --verbose=2 "$app"

# Preserve any prior build until the new bundle passes verification.
if test -d build/BloodyClipper.app; then
    mv build/BloodyClipper.app "$stage/previous.app"
fi
mv "$app" build/BloodyClipper.app
printf 'Built %s/build/BloodyClipper.app\n' "$PWD"
