# BloodyClipper

<img src="assets/bloodyclipper.svg" width="80" height="80" alt="BloodyClipper drop">

A first macOS desktop compressor built with [Blood](https://github.com/anomalyco/blood) and its [native UI packages](https://github.com/anomalyco/blood/tree/v0.0.19/pkg/ui). Pick a batch of files and give the whole set a size limit.

Blood owns the window, file selection, limit, process invocation and clipboard handoff. [RustyClipper](https://github.com/entrptaher/RustyClipper) provides the codecs, size fitting and file verification through its local CLI. The macOS bundle includes a local copy of that CLI and its media worker. The two apps share the same compression engine, so matching output sizes are expected.

## Build a local macOS app

Use an Apple Silicon Mac with macOS 15+, Xcode Command Line Tools, Blood 0.0.19 and a RustyClipper build that supports `compress --json --total`. The package lock pins the compiler-matched Blood libraries. Blood downloads them on first build.

```sh
blood pkg fetch
blood check
blood test
sh macos/package.sh /Applications/RustyClipper.app
sh macos/check-package.sh
```

Pass the path to your own trusted RustyClipper build if it lives elsewhere. Set `BLOOD_ROOT` to the toolchain directory containing its license notices if you use a nonstandard Blood installation.

Double-click **build/BloodyClipper.app** in Finder. Packaging copies the two engine executables into the bundle and ad hoc signs them and the app. The app resolves its bundled helper relative to its own executable. You can move the bundle after building. The smoke test verifies its signature and processes a generated JPEG from a relocated copy without opening a window.

This build is for local testing. No binary is published. The package has no Developer ID signature or notarization. Review all dependency redistribution terms and notices before sharing a binary.

## How to use it

- **Choose files** accepts multiple files. **Paste files** reads copied file references from Finder.
- Click **Total** to cycle between 2, 10 and 25 MB, then choose **Compress**. Outputs are written beside the originals using the engine’s naming rules.
- **Copy results** puts the reported output paths on the clipboard as file references for pasting into a compatible app. **Clear** resets the selection and limit. Written files stay on disk.

## Test without opening a window

```sh
./build/BloodyClipper.app/Contents/MacOS/BloodyClipper "$PWD/example.jpg" "$PWD/clip.mov"
```

Passing paths runs the same batch code with a combined 2 MB cap, prints byte totals and result paths on standard error and exits with status 0 on success or 1 on failure. Use disposable fixtures because successful runs create files.

To run the loose executable instead, set `BLOODYCLIPPER_ENGINE` to the absolute path of the RustyClipper executable or put `rustyclipper` on PATH, then run `build/bloodyclipper`.

Three Blood tests cover a headless window mount, bundle-relative executable lookup and invalidation of stale results. Native picker and clipboard interaction still need live testing. This early version waits synchronously for the engine. There is no background queue, drag-and-drop or automatic clipboard monitoring yet.

## Dependencies

[Blood and Blood UI](BLOOD-LICENSE.txt) are MIT-licensed. See Blood’s [third-party notices](https://github.com/anomalyco/blood/blob/v0.0.19/THIRD-PARTY-NOTICES.md). The original BloodyClipper artwork comes from [RustyClipper commit 1c543bd](https://github.com/entrptaher/RustyClipper/blob/1c543bd95cde7aef30fbb2933f035f7d1ae49a92/assets/bloodyclipper.svg). The packaging script copies the engine’s license and notice files from its Resources directory.
