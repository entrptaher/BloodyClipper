# BloodyClipper

A first macOS desktop compressor built with [Blood](https://github.com/anomalyco/blood) and its [native UI packages](https://github.com/anomalyco/blood/tree/v0.0.19/pkg/ui). Pick a batch of files and give the whole set a size limit.

Blood owns the window, file selection, limit, process invocation and clipboard handoff. [RustyClipper](https://github.com/entrptaher/RustyClipper) provides the codecs, size fitting and file verification through its local CLI. The two apps share the same compression engine, so matching output sizes are expected.

## Run

Use an Apple Silicon Mac with macOS 15+, Xcode Command Line Tools, Blood 0.0.19 and a RustyClipper build that supports `compress --json --total`. The package lock pins the compiler-matched Blood libraries. Blood downloads them on first build.

```sh
blood pkg fetch
blood check
blood test
mkdir -p build
blood build bloodyclipper.main -o build/bloodyclipper
export BLOODYCLIPPER_ENGINE="/Applications/RustyClipper.app/Contents/MacOS/rustyclipper"
./build/bloodyclipper
```

Set the environment variable to your actual RustyClipper executable if it lives elsewhere. Without the variable, BloodyClipper looks for `rustyclipper` on PATH.

- **Choose files** accepts multiple files. **Paste files** reads copied file references from Finder.
- Click **Total** to cycle between 2, 10 and 25 MB, then choose **Compress**. Outputs are written beside the originals using the engine’s naming rules.
- **Copy results** puts the reported output paths on the clipboard as file references for pasting into a compatible app. **Clear** resets the selection and limit. Written files stay on disk.

## Test without opening a window

```sh
./build/bloodyclipper "$PWD/example.jpg" "$PWD/clip.mov"
```

Passing paths runs the same batch code with a combined 2 MB cap, prints byte totals and result paths on standard error and exits with status 0 on success or 1 on failure. Use disposable fixtures because successful runs create files.

The two Blood tests cover a headless window mount and invalidation of stale results. Native picker and clipboard interaction still need live testing. This early version waits synchronously for the engine. There is no background queue, drag-and-drop, automatic clipboard monitoring, or standalone distribution yet.

## Dependencies

[Blood and Blood UI](BLOOD-LICENSE.txt) are MIT-licensed. See Blood’s [third-party notices](https://github.com/anomalyco/blood/blob/v0.0.19/THIRD-PARTY-NOTICES.md). RustyClipper is an external program, distributed separately.
