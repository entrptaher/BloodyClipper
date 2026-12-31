# Matched native batch timing

BloodyClipper 0.5.0 finished first in all 12 timed pairs against [RustyClipper build 12](https://github.com/entrptaher/RustyClipper/tree/71750231bc7fffb338e743e035b75654eff094ca). Each batch had the same output size and matched content checks across both apps.

| Metric | RustyClipper | BloodyClipper |
|---|---:|---:|
| PDF, video and JPEG, median | 954.48 ms | 931.55 ms |
| Three copies of one JPEG, median | 85.39 ms | 69.77 ms |
| Complete signed app | 13,740,873 B | 4,283,505 B |
| Mixed batch output | 1,655,068 B | 1,655,068 B |
| Three JPEGs output | 1,487,301 B | 1,487,301 B |

[Final measurements and hashes](final.json) · [Earlier builds](before.json) · [Isolated WebAssembly test](../queue-wasm/README.md)

The Blood tray bundles a smaller Rust helper with optional parallel processing for small images. RustyClipper ships more features. This comparison measures the products as packaged. Both rely on RustyClipper compression code. It cannot separate language effects from packaging and scheduling. The mixed-batch lead was just 2.4% on this machine. The UI changes were outside the timed path.

## Reproduce

Use two trusted signed macOS bundles, the RustyClipper checkout, Python 3.10+ with PyMuPDF, FFmpeg and the Swift compiler. The command below creates disposable inputs. Use a fresh fixture directory for each run. Run from the directory containing this script.

```sh
fixtures=$(mktemp -d)
swift "$RUST_SOURCE/tests/MediaFixtures.swift" "$fixtures"
python3 race.py "$RUST_SOURCE/target/RustyClipper.app" "$BLOOD_SOURCE/build/BloodyClipper.app" "$fixtures" local.json
```

The runner copies each bundle to temporary storage, verifies the signatures and requires identical MediaWorker hashes. It measures the signed regular-file lengths in decimal bytes. Both apps use Balanced and a combined limit of 2,000,000 bytes. The original 0.5.0 build used these defaults. The runner now passes both options explicitly to each app. Use BloodyClipper 0.6.0 or newer when rerunning.

One test uses a generated two-page PDF, a one-second ProRes movie and a JPEG. The other uses three copies of the same JPEG under distinct names. Each test warms up each app once and runs six timed pairs, alternating which app runs first. Fresh input copies, checksum validation and decoding happen outside the timer. The timer covers process launch, compression and exit. It excludes the GUI, clipboard and network.

Every run verifies unchanged input hashes, three result files, per-file byte counts and the combined cap. The warm-up and final pair also compare all rendered PDF pages, decoded video frames in YUV420P and whole JPEG file hashes. Regenerating the fixtures can change the container metadata, so check the recorded input hashes before comparing independent runs. These small local samples cannot establish broader speed or quality rankings.
