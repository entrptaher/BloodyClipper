# Compression mode checks

Tested on Apple silicon with the signed BloodyClipper 0.6.0 and [RustyClipper build 13](https://github.com/entrptaher/RustyClipper/tree/2eebe29cda2bc75b022e1428b86f34487f5cf176) bundles. Both use the same MediaWorker. Each run used fresh copies of the same generated inputs. Both apps returned the same output sizes and the input checksums stayed unchanged.

| Test | Result from each app |
|---|---|
| Smart on a 1,038,753-byte JPEG | 429,860 bytes, sampled PSNR 36.6 dB |
| Aggressive on the same JPEG | 371,904 bytes |
| Lossless on a JPEG, PDF and movie | All three originals kept |
| Smart on all three files without a limit | 2,123,252 bytes combined |
| Smart on all three files under a 2 MB combined limit | 1,589,076 bytes combined |
| Smart with 1 MB per file | 429,860-byte JPEG, 594,210-byte PDF and 565,006-byte video |

## A 30-minute video under 1 MB

For a generated 1,041,174,313-byte, 1280 × 720 video at 30 fps without audio, both apps warned “Quality risk · Try ~356 MB or trim” and wrote no file. The number is a heuristic for this particular clip. The same duration at another resolution, frame rate or source bitrate can produce a different suggestion.

To repeat this case, use FFmpeg with libx264 and a disposable folder with at least 1.1 GB free. Set RUST_SOURCE and BLOOD_SOURCE to the two project directories.

```sh
work=$(mktemp -d)
ffmpeg -f lavfi -i 'testsrc2=1280x720:rate=30:duration=5' -c:v libx264 -preset veryfast -threads 2 -b:v 4400k -maxrate 4400k -minrate 4400k -bufsize 4400k -x264-params 'nal-hrd=cbr' "$work/segment.mp4"
ffmpeg -stream_loop 359 -i "$work/segment.mp4" -c copy "$work/long.mp4"
"$RUST_SOURCE/target/RustyClipper.app/Contents/MacOS/rustyclipper" compress --total 1MB "$work/long.mp4"
"$BLOOD_SOURCE/build/BloodyClipper.app/Contents/MacOS/BloodyClipper" --total 1MB "$work/long.mp4"
```

Both commands should exit with status 1 for this deliberately infeasible request. Generate shorter samples with RustyClipper’s `tests/MediaFixtures.swift`. File bytes may differ across encoder versions. [See the dropdown recording](../assets/dropdowns.mp4) for the separate offscreen UI test.
