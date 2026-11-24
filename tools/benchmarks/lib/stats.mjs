/**
 * Exact statistical summary helpers for benchmark distributions.
 * Reports both nearest-rank and linear-interpolated (R-7) percentiles alongside
 * n and raw samples. Enforces NO arbitrary speed thresholds.
 */

export function percentileNearestRank(sortedValues, p) {
  if (!Array.isArray(sortedValues) || sortedValues.length === 0) return null;
  const rank = Math.ceil((p / 100) * sortedValues.length);
  const idx = Math.min(sortedValues.length - 1, Math.max(0, rank - 1));
  return sortedValues[idx];
}

export function percentileLinearR7(sortedValues, p) {
  if (!Array.isArray(sortedValues) || sortedValues.length === 0) return null;
  if (sortedValues.length === 1) return sortedValues[0];
  const pos = (p / 100) * (sortedValues.length - 1);
  const lo = Math.floor(pos);
  const hi = Math.ceil(pos);
  if (lo === hi) return sortedValues[lo];
  const frac = pos - lo;
  return sortedValues[lo] + frac * (sortedValues[hi] - sortedValues[lo]);
}

export function round3(v) {
  if (typeof v !== 'number' || !Number.isFinite(v)) return null;
  return Math.round(v * 1000) / 1000;
}

export function summarizeDistribution(values) {
  const clean = values.filter((v) => typeof v === 'number' && Number.isFinite(v));
  const sorted = [...clean].sort((a, b) => a - b);
  const n = sorted.length;
  if (n === 0) {
    return {
      n: 0,
      minMs: null,
      maxMs: null,
      meanMs: null,
      p50Ms: null,
      p95Ms: null,
      p99Ms: null,
      p50NearestRankMs: null,
      p95NearestRankMs: null,
      p99NearestRankMs: null,
      rawSamplesMs: [],
    };
  }
  const sum = sorted.reduce((acc, x) => acc + x, 0);
  return {
    n,
    minMs: round3(sorted[0]),
    maxMs: round3(sorted[n - 1]),
    meanMs: round3(sum / n),
    p50Ms: round3(percentileLinearR7(sorted, 50)),
    p95Ms: round3(percentileLinearR7(sorted, 95)),
    p99Ms: round3(percentileLinearR7(sorted, 99)),
    p50NearestRankMs: round3(percentileNearestRank(sorted, 50)),
    p95NearestRankMs: round3(percentileNearestRank(sorted, 95)),
    p99NearestRankMs: round3(percentileNearestRank(sorted, 99)),
    rawSamplesMs: clean.map((v) => round3(v)),
  };
}
