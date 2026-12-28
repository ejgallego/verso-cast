// Copyright (c) 2026 Lean FRO LLC. Released under Apache-2.0.
const quantile = (sorted, q) => {
  const index = (sorted.length - 1) * q, low = Math.floor(index);
  return sorted[low] + (sorted[Math.ceil(index)] - sorted[low]) * (index - low);
};
export const summarize = samples => {
  const sorted = [...samples].sort((a, b) => a - b);
  return { median: quantile(sorted, 0.5), p25: quantile(sorted, 0.25), p75: quantile(sorted, 0.75), min: sorted[0] };
};

// Compare the same version in each root before sorting. Positive values favor reuse.
export function pairedSavings({ full, incremental }, phase = "total") {
  if (!full.length || full.length !== incremental.length) throw Error("Expected matched preview samples");
  const saved = full.map((row, i) => row[phase] - incremental[i][phase]);
  if (!saved.every(Number.isFinite)) throw Error("Missing or invalid preview samples for " + phase);
  return { medianSavedMs: summarize(saved).median, wins: saved.filter(ms => ms > 0).length, runs: saved.length };
}
