# Queue counting in WebAssembly

This experiment measures one operation shared by both trays. When a checkbox changes, how quickly can the queue add up the selected files that are ready to share?

On an Apple silicon Mac using Node 24.13.0, one selection update and scan across 64 rows took a median of **24.5 ns in the Rust probe** and **27.8 ns in the Blood probe**. The difference is a few nanoseconds. This result does not predict how fast the desktop apps open menus or compress files.

## Reproduce

Use Python 3.10+, Node 20+, Blood 0.0.19 with wasm-ld and Rust 1.100.1 with the wasm32-unknown-unknown standard library. Put the tools on PATH. Run from this directory, passing two trusted source checkouts.

```sh
python3 bench.py /path/to/RustyClipper /path/to/BloodyClipper > local.json
```

The runner extracts RustyClipper’s `selected`, `ready` and `bytes` methods and BloodyClipper’s `selected_size` function from the queue source files. It inserts them into the included minimal data adapters and builds both probes with optimization level 3 and ThinLTO. The runner uses a fresh temporary directory and makes no changes to the checkouts. Compare the generated source hashes in [results.json](results.json) before interpreting a rerun. The extraction depends on the method names and formatting of the tested revisions.

## What the numbers cover

* Each module runs in the same Node process with no host imports. A separate JavaScript calculation checks 192 combinations of input sizes, selection and readiness per module. Totals stay within the 32-bit Rust WASM integer range.
* Each timed call constructs a 64-row queue once, then toggles a selection and sums the ready selection 32,771 times. Every eighth item is pending. The other items cycle through 594,295, 565,006 and 495,767 bytes. The selected index advances by 17 positions on each update.
* Eight warm-up pairs precede 20 measured pairs in alternating order. Each call returns a checksum verified against JavaScript outside the timer. The report divides median call time by the number of updates.
* The probes include loop, allocation and call overhead. Their simplified row representations preserve the relevant data types but omit desktop-only fields. They measure optimized counting code plus the adapters, not the memory layout of the full application. They exclude WASM startup, GUI rendering, clipboard access, file I/O, media codecs and web app delivery. Neither desktop app was ported to WASM by this experiment.
