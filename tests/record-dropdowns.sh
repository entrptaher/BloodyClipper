#!/bin/sh
# Render at 2x using the shipping Blood UI event loop and private preferences.
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
repo=$PWD
tmp=$(mktemp -d "${TMPDIR:-/tmp}/dropdowns.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
cp -R src macos package.blood package.lock "$tmp/"
cd "$tmp"
mkdir frames
sed '/^pub fn main()/,$d' src/main.blood > driver
cat driver "$repo/tests/dropdowns.blood.in" >src/main.blood
blood pkg fetch
blood build bloodyclipper.main -o check-dropdowns
./check-dropdowns 2>trace.txt || { tail -12 trace.txt >&2; exit 1; }
./check-dropdowns verify
clang -Wall -Wextra -Werror -fobjc-arc -framework Foundation -framework CoreGraphics "$repo/tests/Pointer.m" -o pointer
./pointer <trace.txt | ffmpeg -loglevel error -y -f rawvideo -pix_fmt bgra -s 916x608 -r 30 -i - -vf 'pad=1024:720:54:56:color=0x151218' -c:v libx264 -crf 14 -pix_fmt yuv420p -movflags +faststart dropdowns.mp4
test "$(ffprobe -v error -select_streams v:0 -show_entries stream=nb_frames -of csv=p=0 dropdowns.mp4)" = 300
cp dropdowns.mp4 "$repo/build/dropdowns.mp4"
cp trace.txt "$repo/build/dropdowns.trace"
echo "Saved build/dropdowns.mp4 and build/dropdowns.trace"
