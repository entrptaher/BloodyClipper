#!/bin/sh
# Offscreen checks. Only private test boards and synthetic media.
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
engine="$PWD/build/BloodyClipper.app/Contents/MacOS/rustyclipper"
test -x "$engine" || { echo "Run sh macos/package.sh first" >&2; exit 1; }
temp=$(mktemp -d "$PWD/build/verify.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
blood test
clang -Wall -Wextra -Werror -fobjc-arc -framework AppKit -DBC_CLIPBOARD_TESTS macos/ClipboardTests.m -o "$temp/clipboard"
"$temp/clipboard"
clang -fobjc-arc -framework AppKit -framework QuartzCore -DBC_DROP_TESTS macos/DropTests.m -o "$temp/drop"
"$temp/drop"
clang -Wall -Wextra -Werror -fobjc-arc -framework Foundation macos/Worker.m macos/WorkerTests.m -o "$temp/worker"
"$temp/worker" "$engine"
clang -fobjc-arc -framework AppKit -DBC_CLIPBOARD_TESTS macos/Worker.m macos/FlowTests.m -o "$temp/flow"
"$temp/flow" "$engine" "$temp/captures"
sh macos/check-package.sh
