"""Time the two signed app executables on the same generated files."""
import argparse
import hashlib
import json
import platform
import plistlib
import shutil
import statistics
import subprocess as sp
import tempfile
import time
from pathlib import Path

import fitz

INPUTS = ["Book.pdf", "Recording.mov", "Photo.jpg"]
CAP = 2_000_000


def sha(data):
    return hashlib.sha256(data).hexdigest()


def hashfile(path):
    return sha(path.read_bytes())


def content_digest(path):
    if path.suffix == ".pdf":
        with fitz.open(path) as doc:
            return [sha(page.get_pixmap().samples) for page in doc]
    if path.suffix == ".mp4":
        return sha(sp.check_output([
            "ffmpeg", "-nostdin", "-v", "error", "-i", path, "-map", "0:v",
            "-f", "rawvideo", "-pix_fmt", "yuv420p", "-",
        ]))
    return hashfile(path)


def stage(bundle, root, exe):
    target = root / bundle.name
    shutil.copytree(bundle, target, symlinks=True)
    sp.run(["codesign", "--verify", "--strict", "--deep", target], check=True)
    info = plistlib.loads((target / "Contents/Info.plist").read_bytes())
    paths = [p for p in target.rglob("*") if p.is_file() and not p.is_symlink()]
    metadata = {
        "version": info["CFBundleShortVersionString"],
        "build": info["CFBundleVersion"],
        "bundle_bytes": sum(p.stat().st_size for p in paths),
        "executables": {
            p.name: hashfile(p) for p in paths if p.parent.name in ("MacOS", "Helpers")
        },
    }
    return target / "Contents/MacOS" / exe, metadata


def measure(root, fixtures, sources, commands, report, n):
    stats = {"times_ms": {k: [] for k in commands}, "warmup_ms": {}, "outputs": {}}
    for i in range(n + 1):
        order = list(commands)
        if i and i % 2 == 0:
            order.reverse()
        for key in order:
            with tempfile.TemporaryDirectory(dir=root) as trial:
                folder = Path(trial)
                paths = []
                for j, name in enumerate(sources):
                    dest = folder / (name if sources == INPUTS else f"{j}-{name}")
                    shutil.copyfile(fixtures / name, dest)
                    paths.append(dest)
                start = time.perf_counter_ns()
                run = sp.run(commands[key] + paths, capture_output=True, cwd=folder, timeout=60)
                ms = round((time.perf_counter_ns() - start) / 1e6, 3)
                if run.returncode:
                    raise RuntimeError((run.returncode, run.stdout, run.stderr))
                if i:
                    stats["times_ms"][key].append(ms)
                else:
                    stats["warmup_ms"][key] = ms

                for name, path in zip(sources, paths):
                    assert hashfile(path) == report["inputs"][name]["sha256"]
                files = [p for p in folder.iterdir() if p not in paths and p.is_file()]
                assert len(files) == 3, (files, run.stdout, run.stderr)
                sizes = {p.name: p.stat().st_size for p in files}
                assert sum(sizes.values()) <= CAP
                if i in (0, n):
                    evidence = {
                        p.name: {"bytes": sizes[p.name], "content_digest": content_digest(p)}
                        for p in files
                    }
                    if key in stats["outputs"]:
                        assert stats["outputs"][key] == evidence
                    stats["outputs"][key] = evidence
                assert sizes == {k: v["bytes"] for k, v in stats["outputs"][key].items()}

    a, b = commands
    stats["content_matches"] = stats["outputs"][a] == stats["outputs"][b]
    times = stats["times_ms"]
    stats["median_ms"] = {k: statistics.median(v) for k, v in times.items()}
    stats["blood_faster_pairs"] = sum(x > y for x, y in zip(times[a], times[b]))
    return stats


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rust", type=Path)
    parser.add_argument("blood", type=Path)
    parser.add_argument("fixtures", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--pairs", type=int, default=6)
    args = parser.parse_args()
    if not __debug__:
        parser.error("Do not disable assertions")
    if args.pairs < 2 or args.pairs % 2:
        parser.error("Use a positive even number of pairs")
    report = {
        "machine": sp.check_output(["sysctl", "-n", "hw.model"], text=True).strip(),
        "macOS": platform.mac_ver()[0],
        "cap": CAP, "quality": "balanced",
        "inputs": {
            n: {"bytes": (args.fixtures / n).stat().st_size, "sha256": hashfile(args.fixtures / n)}
            for n in INPUTS
        },
        "order": "one warm-up per app then alternating AB and BA, copied inputs in fresh directories; startup through exit",
        "apps": {}, "tests": {},
    }
    with tempfile.TemporaryDirectory(prefix="clipper-compare-") as scratch:
        root = Path(scratch)
        apps = report["apps"]
        rust, apps["RustyClipper"] = stage(args.rust, root, "rustyclipper")
        blood, apps["BloodyClipper"] = stage(args.blood, root, "BloodyClipper")
        assert len({app["executables"]["MediaWorker"] for app in apps.values()}) == 1
        commands = {
            "RustyClipper": [rust, "compress", "--json", "--quality", "balanced", "--total", "2MB", "--"],
            "BloodyClipper": [blood, "--quality", "balanced", "--total", "2MB", "--"],
        }
        for group, sources in [("mixed", INPUTS), ("three_photos", ["Photo.jpg"] * 3)]:
            stats = measure(root, args.fixtures, sources, commands, report, args.pairs)
            report["tests"][group] = stats
            print(group, stats["median_ms"], "matching outputs", stats["content_matches"])
    args.output.write_text(json.dumps(report, indent=2) + "\n")


if __name__ == "__main__":
    main()
