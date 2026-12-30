<p align="center"><img src="assets/bloodyclipper.svg" width="82" height="82" alt=""></p>
<h1 align="center">BloodyClipper</h1>
<p align="center"><b>Copy a few files. Drag one drop into your draft.</b></p>

BloodyClipper is a local macOS compression tray built with [Blood](https://github.com/anomalyco/blood) and [Blood UI](https://github.com/anomalyco/blood/tree/v0.0.19/pkg/ui). Set one size limit for your attachments. Collect screenshots, photos, recordings, audio and PDFs while you work. Select the finished files and drag them into an app that accepts files.

<p align="center">
  <img src="assets/tray.png" width="48%" alt="Empty BloodyClipper tray">
  <img src="assets/results.png" width="48%" alt="Three selected attachments ready under 2 MB">
</p>

These images use the offscreen Blood renderer with example rows. The live app adds native window controls and a draggable drop beside the title.

## Your first batch

1. Drag files onto the window or the floating drop. Use **Add…** to browse or **Paste** for copied files, images and PDFs. New explicit batches become the selection. Earlier results stay in the tray.
2. Choose a total limit from 1 to 100 MB and a quality setting. The default is 2 MB, Balanced. The limit counts file bytes in decimal MB. An email or chat service can add its own overhead.
3. Auto-compress starts on. Turn it off to stage files, then check the ones to process and press Return. Each batch runs in the background. Limit, quality and automatic mode are saved on this Mac.
4. A check on the drop means every selected result is ready and together they fit. Drag the drop beside the title or click **Float** and drag the floating drop. The list freezes when you press the mouse. An accepted copy clears its checkboxes. Check the receiving draft before you send.
5. **Copy** puts all selected results on the clipboard. A single supported image can also paste as pixels. **Finder** reveals a result. The app keeps the original when the engine cannot usefully shrink it.

**Collect** follows new clipboard items. It starts off at every launch. Background copies arrive unchecked, so a new copy cannot slip into your selection. If several finished results exceed the combined limit, select them and click **Fit** to try again from the originals. Press Return to recompress an existing selection after changing quality.

**Copy back** is a separate opt-in while collecting. It can replace the latest clipboard batch only when every item got smaller and the board still matches that capture. Copying something else during compression leaves your newer clipboard alone. Very rapid changes between polls can be missed.

## Window and queue

| Action | Gesture |
|---|---|
| Browse, paste or copy | ⌘O, ⌘V or ⌘C |
| Select or deselect all | ⌘A |
| Collapse to the drop | Yellow button, Esc, Float or click the header drop |
| Move the drop | Drag it when empty, or hold Option while dragging |
| Reopen the tray | Click the floating drop or choose Open BloodyClipper from the menu bar |
| Hide both surfaces | Red button or ⌘W |
| Stop a batch | Cancel all or ⌘. |
| Quit | ⌘Q |

The tray holds 64 items. Cancel on a running row removes that item, stops the current engine group and queues the surviving members for a fresh fit. Cancel all stops active and queued jobs while keeping completed results. Clear empties the tray. Files already saved remain on disk.

## Storage and privacy

Files are processed locally. File inputs normally produce numbered `.small` copies beside the originals. Clipboard images and other raw payloads are staged in private temporary directories. The app periodically cleans these up after 24 hours. Save permanent copies before expiry. Clipboard monitoring ignores text, concealed, transient and app-generated clipboard items. The queue is in memory. Quitting loses unsaved queue state.

## Build and verify

Use Apple Silicon, macOS 15+, the Xcode command line tools, Blood 0.0.19 and a trusted [RustyClipper](https://github.com/entrptaher/RustyClipper) build that supports `compress --json --total`. Blood UI manages the tray and queue. AppKit supplies clipboard, file dragging and menu integration. The bundled RustyClipper engine and media worker handle compression.

```sh
blood pkg fetch
blood check
sh macos/package.sh /Applications/RustyClipper.app
sh macos/check.sh
```

Adjust the RustyClipper path if necessary. Set `BLOOD_ROOT` to the toolchain directory if it lives outside the default installation. Open `build/BloodyClipper.app` in Finder. The bundle includes both helpers and can be moved after packaging. It is ad hoc signed for local use. There is no notarized installer.

To process files without opening a window, pass their paths. This uses the same background worker with a 2 MB total and Balanced quality. It prints the byte totals and resulting paths to standard error. An original path can appear when the input was already small enough.

```sh
./build/BloodyClipper.app/Contents/MacOS/BloodyClipper Book.pdf Recording.mov Photo.jpg
```

A loose development binary uses `BLOODYCLIPPER_ENGINE` or searches PATH for `rustyclipper`. The packaged app uses its bundled engine.

The checks exercise queue state, private pasteboards, cancellation and requeueing, drag payloads, and a relocated bundle. The live Finder picker and drops into third-party chats require interactive verification.

### Smaller local bundle

[See the measured comparison](docs/benchmark.md). The complete signed app is 4.23 MB, down from 15.31 MB with the full helper. It matched RustyClipper’s 1.66 MB output for a three-file batch.

With Rust 1.99+ and Cargo available, pass an explicit trusted [RustyClipper source checkout](https://github.com/entrptaher/RustyClipper/tree/c2ab713c180896ba6b61b09746e69d1ed32b1440) to the alternative packaging script.

```sh
sh macos/package-lean.sh /path/to/RustyClipper
sh macos/check-package.sh
```

The parallel release needs RustyClipper source with the optional `parallel-batch` implementation in `src/cli.rs`. An older checkout such as the one linked above retains serial processing. Small images can run alongside another job in a capped batch. Desktop arrivals and completed batches now wake the tray immediately. Clipboard collection checks for changes every 100 ms while enabled.

This builds the same `build/BloodyClipper.app` with a file-only helper. It stages six unmodified RustyClipper modules in a temporary build directory, uses [locked codec dependencies](macos/lean/Cargo.lock), and omits the second app's GUI and clipboard runtime. Blood supplies file paths, including for staged clipboard images. TIFF files still go through MediaWorker. The private raw clipboard conversion command and MCP server are outside this helper's scope.

The script reuses an existing `target/RustyClipper.app/Contents/Helpers/MediaWorker` from the checkout when present. Ensure it matches the source. Otherwise it runs the checkout's Swift worker build script. Available license notices are copied into the bundle. The original `macos/package.sh` remains available if you only have an app bundle.

## Dependencies

[Blood and Blood UI](BLOOD-LICENSE.txt) are MIT-licensed. See Blood’s [third-party notices](https://github.com/anomalyco/blood/blob/v0.0.19/THIRD-PARTY-NOTICES.md). The [original drop artwork](https://github.com/entrptaher/RustyClipper/blob/1c543bd95cde7aef30fbb2933f035f7d1ae49a92/assets/bloodyclipper.svg) comes from this project's earlier design. The packaging script copies available dependency notices. Review redistribution terms before distributing a binary.
