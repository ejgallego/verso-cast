// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
import assert from "node:assert/strict";
import test from "node:test";
import { pairedSavings, summarize } from "../../tools/bench-stats.mjs";

const rows = (...totals) => totals.map(total => ({ total }));

test("medians use both middle samples for even counts and preserve version order", () => {
  const times = [20, 3, 8, 2];
  assert.equal(summarize(times).median, 5.5);
  assert.deepEqual(times, [20, 3, 8, 2]);
  assert.equal(summarize([4]).median, 4);
});

test("paired savings compare the same versions before taking the median", () => {
  // Separate medians suggest a 2 ms gain. Two of three versions actually lose 1 ms.
  const full = rows(1, 10, 11);
  const incremental = rows(2, 11, 8);
  assert.deepEqual(pairedSavings({ full, incremental }), { medianSavedMs: -1, wins: 1, runs: 3 });
  assert.deepEqual(pairedSavings({ full: rows(8, 5), incremental: rows(8, 2) }),
    { medianSavedMs: 1.5, wins: 1, runs: 2 });
  assert.throws(() => pairedSavings({ full, incremental: rows(2) }), /matched/);
  assert.throws(() => pairedSavings({ full, incremental }, "edit"), /edit/);
});

test("report edit cost even when a cursor move pays for it", () => {
  const samples = { full: [{ edit: 4, total: 8 }], incremental: [{ edit: 6, total: 7 }] };
  assert.deepEqual(pairedSavings(samples, "edit"), { medianSavedMs: -2, wins: 0, runs: 1 });
  assert.deepEqual(pairedSavings(samples), { medianSavedMs: 1, wins: 1, runs: 1 });
});
