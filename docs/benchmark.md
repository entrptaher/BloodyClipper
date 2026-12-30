# Earlier comparison of BloodyClipper and RustyClipper

[See the 0.5.0 comparison](native-race/README.md) for the current tray.

**BloodyClipper used 69.20% fewer app bytes. Both apps produced a 1.66 MB batch.** These figures are from the signed Apple silicon builds on 30 December 2026.

| Measured in bytes | RustyClipper | BloodyClipper |
|---|---:|---:|
| App executable | 11,766,224 | 1,684,464 |
| Additional file-only helper | Included above | 683,504 |
| Media worker | 612,848 | 612,848 |
| Resources, signatures and info | 1,356,713 | 1,249,265 |
| **Complete signed app** | **13,735,785** | **4,230,081** |

The measurement sums the lengths of all regular files inside each .app, skipping symbolic links. It includes icons, notices, helpers and signatures. Decimal MB here describes file bytes. Filesystem allocation, download size and RAM are different measurements. [Per-file counts and fixture hashes](bundle-report.json)

The original BloodyClipper build was 15,312,305 bytes because it shipped the full RustyClipper GUI alongside its own UI. The [smaller packaging method](../macos/package-lean.sh) builds a Rust file helper that retains the same encoders and size-fitting logic. RustyClipper also ships features such as its MCP server and preview tools. This is a packaging comparison between two products with different features, not a language benchmark.

## Identical compression request

We used byte-matched copies of three generated files, Balanced quality, a 2,000,000-byte combined cap and the same media worker. Both programs processed the original files with resizing allowed.

| File | Input | RustyClipper | BloodyClipper |
|---|---:|---:|---:|
| PDF | 2,352,504 | 594,295 | 594,295 |
| MOV → MP4 | 9,118,489 | 565,006 | 565,006 |
| JPEG | 1,038,753 | 495,767 | 495,767 |
| **Total** | **12,509,746** | **1,655,068** | **1,655,068** |

The JPEG hashes matched. The rendered PDF pages and decoded video frames matched in a separate check. The PDF and MP4 containers had different hashes. The output check covers only these samples.

## Complete batch timing

On an Apple silicon Mac mini (Mac16,10), the updated Blood app completed the batch in **955 ms median** versus **972 ms** for RustyClipper. Each executable ran once to warm up, then eight times in alternating order, using fresh copies per trial. Wall time starts before launching the executable and ends after it exits. Copying inputs, decoding results and checking the files were outside the timer.

| Application | Median | Range | Batch result |
|---|---:|---:|---:|
| RustyClipper | 972.45 ms | 965.27–1,009.94 ms | 1,655,068 B |
| BloodyClipper | 954.75 ms | 946.83–1,011.60 ms | 1,655,068 B |

The median difference is 17.7 ms, about 1.8%. Blood finished first in seven pairs. Both can vary by more than this margin. This is a short local observation, not a general speed ranking. [All measurements and decoded output digests](latency.json)

The production RustyClipper CLI ran serially. The lean Blood package turns on the shared engine's optional parallel-batch feature. It overlaps small still images with another job, then joins the workers before fitting and publishing the selection. The GUI and its entry-point latency were outside this comparison.

## Reproduce

Build the [RustyClipper checkout](https://github.com/entrptaher/RustyClipper/tree/c2ab713c180896ba6b61b09746e69d1ed32b1440) and then use the [smaller local bundle](../README.md#smaller-local-bundle) instructions. Run the two commands against separate, identical input directories. Both commands can create output files beside inputs.

```sh
"$RUST_APP/Contents/MacOS/rustyclipper" compress --json --quality balanced --total 2MB -- "$INPUT_A"/{Book.pdf,Recording.mov,Photo.jpg}
build/BloodyClipper.app/Contents/MacOS/BloodyClipper "$INPUT_B"/{Book.pdf,Recording.mov,Photo.jpg}
```

For each app, sum the regular files under its bundle. Exact sizes may vary by compiler and SDK.

```sh
for app in "$RUST_APP" build/BloodyClipper.app; do
  find "$app" -type f -exec stat -f '%z' {} + | awk '{n+=$1} END {print n}'
done
```
