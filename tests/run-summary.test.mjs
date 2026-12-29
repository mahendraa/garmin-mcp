import test from 'node:test';
import assert from 'node:assert/strict';
import { summarizeRuns, summarizeMonths } from '../lib/run-summary.ts';

test('summarizes more than sixty runs without averaging individual paces', () => {
  const rows = Array.from({ length: 142 }, (_, i) => ({
    start_time_local: i < 70 ? '2026-01-10T06:00:00' : '2026-12-10T06:00:00',
    distance_m: i < 70 ? 5000 : 10000,
    duration_s: i < 70 ? 1800 : 3600,
  }));
  const totals = summarizeRuns(rows);
  assert.equal(totals.run_count, 142);
  assert.equal(totals.distance_km, 1070);
  assert.equal(totals.duration_seconds, 385200);
  assert.equal(totals.average_pace_seconds_per_km, 360);
  assert.equal(totals.longest_run_km, 10);
  assert.deepEqual(summarizeMonths(rows).map(x => [x.month, x.run_count]), [['2026-01', 70], ['2026-12', 72]]);
});

test('handles missing metrics without inventing pace', () => {
  const totals = summarizeRuns([
    { start_time_local: '2026-01-01', distance_m: 5000, duration_s: null },
    { start_time_local: '2026-01-02', distance_m: null, duration_s: 1800 },
  ]);
  assert.equal(totals.missing_distance_count, 1);
  assert.equal(totals.missing_duration_count, 1);
  assert.equal(totals.average_pace_seconds_per_km, null);
});

test('empty summaries have no pace or monthly groups', () => {
  assert.equal(summarizeRuns([]).run_count, 0);
  assert.equal(summarizeRuns([]).average_pace_seconds_per_km, null);
  assert.deepEqual(summarizeMonths([]), []);
});
