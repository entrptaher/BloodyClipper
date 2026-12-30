import assert from "node:assert/strict";
import fs from "node:fs";

const probes = {};
const cases = [[594295, 565006, 495767], [2000000, 1, 0], [99999999, 99999999, 99999999]];
const report = {node: process.version, rows: 64, warmups: 8, pairs: 20, scans: 32771};
for (const name of ["rust", "blood"]) {
  const data = fs.readFileSync(name + ".wasm");
  const {instance, module} = await WebAssembly.instantiate(data);
  assert.equal(WebAssembly.Module.imports(module).length, 0);
  const api = instance.exports;
  api.__wasm_call_ctors?.();
  probes[name] = api;
  report[name] = {verified_masks: 0, times_ms: []};
  for (const sizes of cases) {
    for (let mask = 0; mask < 8; mask++) {
      for (let ready = 0; ready < 8; ready++) {
        const expected = sizes.reduce((sum, size, i) =>
          sum + ((mask & ready & (1 << i)) ? size : 0), 0);
        assert.equal(api.total(...sizes, mask, ready), BigInt(expected));
        report[name].verified_masks++;
      }
    }
  }
}

function oracle(seed, n) {
  const selected = Array(64).fill(true);
  let sum = 0;
  for (let i = 0; i < n; ++i) {
    const index = (seed + i * 17) % 64;
    selected[index] = !selected[index];
    for (let j = 0; j < 64; ++j) {
      if (j % 8 !== 0 && selected[j]) sum += cases[0][j % 3];
    }
  }
  return BigInt(sum);
}

for (let i = 0; i < report.warmups + report.pairs; ++i) {
  const expected = oracle(i, report.scans);
  for (const name of i % 2 ? ["blood", "rust"] : ["rust", "blood"]) {
    const start = process.hrtime.bigint();
    const actual = probes[name].scan(i, report.scans);
    const elapsed = Number(process.hrtime.bigint() - start) / 1e6;
    assert.equal(actual, expected);
    if (i >= report.warmups) report[name].times_ms.push(elapsed);
  }
}
for (const name of ["rust", "blood"]) {
  const sorted = [...report[name].times_ms].sort((a,b) => a-b);
  const mid = sorted.length / 2;
  report[name].median_ns_per_update_and_scan =
    1e6 * (sorted[mid - 1] + sorted[mid]) / 2 / report.scans;
}
console.log(JSON.stringify(report));
