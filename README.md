<p align="center"><img src="assets/bloodyclipper.svg" width="82" height="82" alt=""></p>
<h1 align="center">BloodyClipper</h1>
<p align="center"><b>Copy a few files. Drag one drop into your draft.</b></p>

BloodyClipper is a local macOS compression tray built with [Blood](https://github.com/anomalyco/blood) and [Blood UI](https://github.com/anomalyco/blood/tree/v0.0.19/pkg/ui). Start in **Smart** mode with **No limit**. Collect screenshots, photos, recordings, audio and PDFs while you work. Select the finished files and drag them into an app that accepts files.

<p align="center">
  <img src="assets/tray.png" width="48%" alt="Empty BloodyClipper tray">
  <img src="assets/results.png" width="48%" alt="Three selected attachments ready to share">
</p>

[Watch both dropdowns in action](assets/dropdowns.mp4) · [Compare signed builds](docs/native-race/README.md) · [WebAssembly queue experiment](docs/queue-wasm/README.md)

These images use the offscreen Blood renderer with example rows. The live app adds native close and minimize buttons beside the draggable drop. The tray follows the Mac’s light or dark appearance and grows to show up to five rows before scrolling.

## Your first batch

1. Drag files onto the window or the floating drop. Use **+** to browse or **Paste** for copied files, images and PDFs. New explicit batches become the selection. Earlier results stay in the tray.
2. Leave **No limit** selected for everyday compression. If a destination has a cap, choose **Combined** for the whole selection or **Per file** for each attachment. Choose Chat (10 MB), Email (20 MB), Upload (100 MB) or enter a custom decimal MB amount and click **Apply**. The examples are shortcuts. Check the receiving app’s rules and leave room for any message overhead.
3. Auto-compress starts on. Turn it off to stage files, then check the ones to process and press Return. Each batch runs in the background. Limit, quality and automatic mode are saved on this Mac.
4. A check on the drop means every selected result is ready and together they fit. Drag the selection into a draft using the handle beside **Copy**, the drop beside the title, or the floating drop. The list freezes when you press the mouse. An accepted copy clears its checkboxes. Check the receiving draft before you send.
5. **Copy** puts all selected results on the clipboard. A single supported image can also paste as pixels. Each row has a copy button and a **…** menu to reveal either file in Finder. The app keeps the original when the engine cannot usefully shrink it.

**Collect clipboard** follows new clipboard items. It starts off at every launch. Background copies arrive unchecked, so a new copy cannot slip into your selection. If several finished results exceed the combined limit, select them and click **Fit to limit** to try again from the originals. Press Return to recompress an existing selection after changing quality.

Open the sliders beside **Paste** to turn on **Copy smaller results back** while collecting. It can replace the latest clipboard batch only when every item got smaller and the board still matches that capture. Copying something else during compression leaves your newer clipboard alone. Very rapid changes between polls can be missed.

## Choosing a mode

- **Smart** checks a decoded sample of supported still images. It can try an alternate quality setting to save space or protect detail. Sample PSNR compares the encoded file with the input at the export dimensions. It can miss local changes.
- **Lossless** checks the decoded pixels of optimized PNGs. Other formats stay unchanged, including their metadata. If the file cannot fit without loss, the app reports that instead of silently reducing quality.
- **Aggressive** gives priority to smaller files and can lose detail.

For tight video budgets, the engine estimates how much room a clip needs from its duration, dimensions, frame rate, source bitrate and audio. Smart can stop an extreme request and suggest a larger budget or a trim. This is an estimate. A review warning prevents automatic copy-back.

Existing High and Balanced preferences migrate to Smart. Smaller becomes Aggressive. Explicitly saved limits carry over. To remove a saved cap, select **No limit**.

## Reading the tray

Without a cap the summary shows the total. With a cap the meter tracks the selection’s combined size or its largest file, depending on the scope. When the selection is too large, the tray shows the excess and offers **Fit to limit**. Each finished row shows how much space you saved or says **Original kept**.

Local images, PDF first pages and video frames load in the background. The play marker distinguishes a video from a still image. Audio and files without a preview use a file type icon. The drop, switches and size meter respect Reduce Motion in macOS.

[See the tray during compression](assets/busy.png)

## Window and queue

| Action | Gesture |
|---|---|
| Browse, paste or copy | ⌘O, ⌘V or ⌘C |
| Select or deselect all | ⌘A |
| Settings | Sliders beside Paste or ⌘, |
| Collapse to the drop | Yellow button, Esc from the tray, ⌘M or click the header drop |
| Move the drop | Drag it when empty, or hold Option while dragging |
| Reopen the tray | Click the floating drop or choose Open BloodyClipper from the menu bar |
| Hide both surfaces | Red button or ⌘W |
| Stop a batch | Cancel all or ⌘. |
| Quit | ⌘Q |

The tray holds 64 items. Cancel on a running row removes that item, stops the current engine group and queues the surviving members for a fresh fit. Cancel all stops active and queued jobs while keeping completed results. The trash icon empties the tray. Files already saved remain on disk.

## Storage and privacy

Files are processed locally. File inputs normally produce numbered `.small` copies beside the originals. Clipboard images and other raw payloads are staged in private temporary directories. The app periodically cleans these up after 24 hours. Save permanent copies before expiry. Clipboard monitoring ignores text, concealed, transient and app-generated clipboard items. The queue is in memory. Quitting loses unsaved queue state.

## Build and verify

Use Apple Silicon, macOS 15+, the Xcode command line tools, Blood 0.0.19 and a trusted [RustyClipper](https://github.com/entrptaher/RustyClipper) build from build 13 or later with Smart mode support. Blood UI manages the tray and queue. AppKit supplies clipboard, file dragging and menu integration. The bundled RustyClipper engine and media worker handle compression.

```sh
blood pkg fetch
blood check
sh macos/package.sh /Applications/RustyClipper.app
sh macos/check.sh
```

Adjust the RustyClipper path if necessary. Set `BLOOD_ROOT` to the toolchain directory if it lives outside the default installation. Open `build/BloodyClipper.app` in Finder. The bundle includes both helpers and can be moved after packaging. It is ad hoc signed for local use. There is no notarized installer.

To process files without opening a window, pass their paths. This uses the same background worker with Smart and no cap. Choose a mode with `--quality smart|lossless|aggressive`. For an optional limit, use `--total 20MB` or `--max-size 2.5MB`. It prints the byte totals and resulting paths to standard error. An original path can appear when the input was already small enough.

```sh
./build/BloodyClipper.app/Contents/MacOS/BloodyClipper Book.pdf Recording.mov Photo.jpg
```

A loose development binary uses `BLOODYCLIPPER_ENGINE` or searches PATH for `rustyclipper`. The packaged app uses its bundled engine.

The checks exercise queue state, private pasteboards, cancellation and requeueing, drag payloads, and a relocated bundle. To include thumbnail and cancellation checks, run `sh macos/check.sh /absolute/photo.jpg /absolute/document.pdf /absolute/video.mov` with local test files. The live Finder picker and drops into third-party chats require interactive verification.

### Reproduce the dropdown video

Run `sh tests/record-dropdowns.sh` with FFmpeg and FFprobe installed. It creates `build/dropdowns.mp4` and a frame-by-frame event log in `build/dropdowns.trace`. The test builds a temporary executable with a headless entry point. It runs the production shell, view, input handling and settings code, sends pointer events to the Blood host, and reads back the app surface. The video adds the cursor and click rings from that trace. It plays at 30 fps, independent of rendering speed. A second invocation checks the saved choices. The recording excludes native window controls and third-party apps.

### Smaller local bundle

The [0.5.0 comparison](docs/native-race/README.md) covers the previous signed builds with matched inputs and legacy Balanced settings. [Current mode checks](docs/smart-checks.md) use 0.6.0 and RustyClipper build 13. The [earlier comparison](docs/benchmark.md) used the 4.23 MB build before previews. That build matched RustyClipper’s 1.66 MB output for a three-file batch.

With Rust 1.99+ and Cargo available, pass an explicit trusted [RustyClipper source checkout](https://github.com/entrptaher/RustyClipper/tree/2eebe29cda2bc75b022e1428b86f34487f5cf176) to the alternative packaging script.

```sh
sh macos/package-lean.sh /path/to/RustyClipper
sh macos/check-package.sh
```

Use a RustyClipper checkout with both the new modes and the optional `parallel-batch` feature. The linked revision includes both. Small images can run alongside another job in a capped batch. Desktop arrivals and completed batches now wake the tray immediately. Clipboard collection checks for changes every 100 ms while enabled.

This builds the same `build/BloodyClipper.app` with a file-only helper. It stages six unmodified RustyClipper modules in a temporary build directory, uses [locked codec dependencies](macos/lean/Cargo.lock), and omits the second app's GUI and clipboard runtime. Blood supplies file paths, including for staged clipboard images. Smart and Aggressive TIFF exports still go through MediaWorker. The private raw clipboard conversion command and MCP server are outside this helper's scope.

The script reuses an existing `target/RustyClipper.app/Contents/Helpers/MediaWorker` from the checkout when present. Ensure it matches the source. Otherwise it runs the checkout's Swift worker build script. Available license notices are copied into the bundle. The original `macos/package.sh` remains available if you only have an app bundle.

## Dependencies

[Blood and Blood UI](BLOOD-LICENSE.txt) are MIT-licensed. See Blood’s [third-party notices](https://github.com/anomalyco/blood/blob/v0.0.19/THIRD-PARTY-NOTICES.md). The [original drop artwork](https://github.com/entrptaher/RustyClipper/blob/1c543bd95cde7aef30fbb2933f035f7d1ae49a92/assets/bloodyclipper.svg) comes from this project's earlier design. The packaging script copies available dependency notices. Review redistribution terms before distributing a binary.
