#!/bin/sh
# Build the file-only helper from a trusted, matching RustyClipper checkout.
set -eu
test "$#" -eq 1 || { echo 'Usage: sh macos/package-lean.sh /path/to/RustyClipper' >&2; exit 2; }
source=$(cd "$1" && pwd -P)
cd "$(dirname "$0")/.."
mkdir -p build
stage=$(mktemp -d "$PWD/build/lean.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Engine.app"
contents="$app/Contents"
mkdir -p "$stage/engine" "$contents/MacOS" "$contents/Helpers" "$contents/Resources"

# Stage the unmodified upstream modules into a private build directory.
cp macos/lean/Cargo.toml macos/lean/Cargo.lock macos/lean/main.rs "$stage/"
for module in cli engine handoff job policy settings; do
    test -f "$source/src/$module.rs" || { echo "Missing RustyClipper module: $module" >&2; exit 1; }
    cp "$source/src/$module.rs" "$stage/engine/"
done
export MACOSX_DEPLOYMENT_TARGET=15.0
# job.rs uses OUT_DIR as a fallback only outside an application bundle.
target="$PWD/build/lean-target"
OUT_DIR="$target/release" cargo build --locked --release --features parallel-batch --manifest-path "$stage/Cargo.toml" --target-dir "$target"
/usr/bin/strip -o "$contents/MacOS/rustyclipper" "$target/release/rustyclipper"

# Reuse the matching media helper and notices when available. A source-only
# checkout can also build it directly into our private staging directory.
reference="$source/target/RustyClipper.app/Contents"
if test -x "$reference/Helpers/MediaWorker"; then
    cp "$reference/Helpers/MediaWorker" "$contents/Helpers/"
else
    cache="$PWD/build/SwiftCache"
    (cd "$source" && sh macos/compile-worker.sh "$contents/Helpers/MediaWorker" "$cache")
    webp=${WEBP_PREFIX:-/opt/homebrew/opt/webp}
    if test -f "$webp/COPYING"; then cp "$webp/COPYING" "$contents/Resources/WebP-LICENSE"; fi
fi
for notice in "$source"/*LICENSE* "$source"/*NOTICE* "$reference"/Resources/*LICENSE* "$reference"/Resources/*NOTICE*; do
    if test -f "$notice"; then cp "$notice" "$contents/Resources/"; fi
done
sh macos/package.sh "$app"
