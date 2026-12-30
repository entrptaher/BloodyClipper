"""Build small WebAssembly queue probes from two local checkouts and print JSON."""
import argparse
import hashlib
import json
import platform
import re
import subprocess
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent


def extract(queue, name, indent):
    prefix = " " * indent
    pattern = rf"^{prefix}(?:pub )?fn {name}\(.*?^{prefix}\}}"
    match = re.search(pattern, queue.read_text(), re.MULTILINE | re.DOTALL)
    if not match:
        raise ValueError(f"Cannot find {name} in {queue}")
    return match[0]


def render(template, code, target):
    text = (HERE / template).read_text()
    target.write_text(text.replace("// INSERT_QUEUE_METHODS", code))
    return hashlib.sha256(target.read_bytes()).hexdigest()


def version(tool):
    return subprocess.check_output([tool, "-V"], text=True).strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rustyclipper", type=Path)
    parser.add_argument("bloodyclipper", type=Path)
    args = parser.parse_args()
    rust = args.rustyclipper / "src/queue.rs"
    blood = args.bloodyclipper / "src/queue.blood"
    methods = [extract(rust, name, 4) for name in ("selected", "ready", "bytes")]
    tally = extract(blood, "selected_size", 0)
    with tempfile.TemporaryDirectory(prefix="queue-wasm-") as temp:
        root = Path(temp)
        (root / "src").mkdir()
        (root / "package.blood").write_text(
            'Package { name:"probe", ffi:Ffi {symbols:["total","scan"]} }\n'
        )
        rust_hash = render("adapter.rs.in", "\n".join(methods), root / "probe.rs")
        blood_hash = render("adapter.blood.in", tally, root / "src/probe.blood")
        target = ["--target", "wasm32-unknown-unknown"]
        subprocess.run([
            "rustc", "--edition=2024", "--crate-type=cdylib", *target,
            "-C", "opt-level=3", "-C", "lto=thin", "-C", "strip=symbols",
            "probe.rs", "-o", "rust.wasm",
        ], cwd=root, check=True)
        subprocess.run([
            "blood", "build", "probe", "--emit", "cdylib", *target,
            "--opt", "3", "--lto", "thin", "-o", "blood.wasm",
        ], cwd=root, stdout=subprocess.DEVNULL, check=True)
        data = subprocess.check_output(["node", HERE / "run.mjs"], cwd=root)
        report = json.loads(data)
        report["source_sha256"] = {"rust": rust_hash, "blood": blood_hash}
        report["platform"] = platform.platform()
        report["toolchains"] = {"rust": version("rustc"), "blood": version("blood")}
        print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
