export type SummaryRun = {
  start_time_local: string;
  distance_m: number | null;
  duration_s: number | null;
};

export function summarizeRuns(runs: SummaryRun[]) {
  let distance = 0, duration = 0, longest = 0, paceDistance = 0, paceDuration = 0;
  let missingDistance = 0, missingDuration = 0;
  for (const run of runs) {
    const d = run.distance_m == null ? NaN : Number(run.distance_m);
    const t = run.duration_s == null ? NaN : Number(run.duration_s);
    const validDistance = Number.isFinite(d) && d >= 0;
    const validDuration = Number.isFinite(t) && t >= 0;
    if (validDistance) { distance += d; longest = Math.max(longest, d); } else missingDistance++;
    if (validDuration) duration += t; else missingDuration++;
    if (validDistance && validDuration && d > 0) { paceDistance += d; paceDuration += t; }
  }
  const round = (n: number) => Math.round(n * 100) / 100;
  return {
    run_count: runs.length,
    distance_km: round(distance / 1000),
    duration_seconds: Math.round(duration),
    average_pace_seconds_per_km: paceDistance > 0 ? Math.round(paceDuration / (paceDistance / 1000)) : null,
    longest_run_km: round(longest / 1000),
    missing_distance_count: missingDistance,
    missing_duration_count: missingDuration,
  };
}

export function summarizeMonths(runs: SummaryRun[]) {
  const groups = new Map<string, SummaryRun[]>();
  for (const run of runs) {
    const month = run.start_time_local.slice(0, 7);
    const group = groups.get(month) ?? [];
    group.push(run);
    groups.set(month, group);
  }
  return [...groups.entries()].sort(([a], [b]) => a.localeCompare(b))
    .map(([month, rows]) => ({ month, ...summarizeRuns(rows) }));
}
