#!/bin/sh
# Exercise both embedded helpers after moving the bundle into a path with spaces.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "$PWD/build/smoke.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
app="$tmp/Moved BloodyClipper.app"
cp -R build/BloodyClipper.app "$app"
codesign --verify --strict --deep "$app"
cd "$tmp"
sips -s format jpeg -s formatOptions 100 "$app/Contents/Resources/BloodyClipper.icns" \
    --out "Source image.jpg" >/dev/null
before=$(cksum "Source image.jpg")
BLOODYCLIPPER_ENGINE=/nonexistent "$app/Contents/MacOS/BloodyClipper" "$tmp/Source image.jpg"
test "$before" = "$(cksum "Source image.jpg")"
set -- "./Source image.small."*
test "$#" -eq 1
test -s "$1"
test "$(stat -f %z "$1")" -le 2000000
sips -g pixelWidth -g pixelHeight "$1"
