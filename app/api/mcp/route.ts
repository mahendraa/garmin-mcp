import { createMcpHandler, McpServer } from '@modelcontextprotocol/server';
import { pipeline } from '@supabase/middleware';
import { fromSupabaseUrl, withOAuthProtectedResource, withSupabase } from '@supabase/server';
import { z } from 'zod';
import { summarizeRuns, summarizeMonths, type SummaryRun } from '../../../lib/run-summary';
import { pageOtherMessages } from '../../../lib/fit-message-page';
import { scopedActivities } from '../../../lib/supabase/runner-scope';

type Split = { km_index: number; split_sec: number };
type FitField = { name: string; value: unknown; units?: string | null };
type FitMessage = { type: string; fields: FitField[] };
type ActivityDetail = { fit_data?: { messages?: FitMessage[] } };
type Run = {
  id?: string;
  activity_type: string;
  start_time_local: string;
  distance_m: number;
  duration_s: number;
  avg_hr: number | null;
  max_hr: number | null;
  import_state: 'new' | 'imported' | 'ignored';
  activity_splits: Split[] | null;
};

function presentRun(run: Run) {
  const distanceKm = Number(run.distance_m) / 1000;
  const durationSec = Number(run.duration_s);
  const splits = run.activity_splits ?? [];
  return {
    activity_id: run.id ?? null,
    date_local: run.start_time_local,
    activity_type: run.activity_type,
    distance_km: Math.round(distanceKm * 100) / 100,
    duration_seconds: Math.round(durationSec),
    average_pace_seconds_per_km: distanceKm > 0 ? Math.round(durationSec / distanceKm) : null,
    average_heart_rate_bpm: run.avg_hr,
    maximum_heart_rate_bpm: run.max_hr,
    review_state: run.import_state,
    per_km_splits_seconds: [...splits]
      .sort((a, b) => a.km_index - b.km_index)
      .map((split) => ({ km: split.km_index, seconds: Number(split.split_sec) })),
    splits_available: splits.length > 0,
  };
}

function validLocalDate(value: string) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === value;
}

function nextLocalDate(date: string) {
  const next = new Date(date + 'T00:00:00Z');
  next.setUTCDate(next.getUTCDate() + 1);
  return next.toISOString().slice(0, 10);
}

const dateInput = z.string().refine(
  (date) => validLocalDate(date) && date >= '1900-01-01' && date <= '9998-12-31',
  'Use a valid date between 1900-01-01 and 9998-12-31',
);
const rangeInput = z.object({ start_date: dateInput, end_date: dateInput })
  .refine(({ start_date, end_date }) => start_date <= end_date, 'Start date must precede or equal end date');

async function readSummaryRows(supabase: any, start: string, end: string): Promise<SummaryRun[]> {
  const rows: SummaryRun[] = [];
  const size = 500;
  for (let offset = 0; offset < 100000; offset += size) {
    const { data, error } = await (await scopedActivities(supabase, 'id, start_time_local, distance_m, duration_s')).query
      .ilike('activity_type', '%running%').neq('import_state', 'ignored')
      .gte('start_time_local', start + ' 00:00:00').lt('start_time_local', nextLocalDate(end) + ' 00:00:00')
      .order('start_time_local', { ascending: true }).order('id', { ascending: true })
      .range(offset, offset + size - 1);
    if (error) throw new Error('Could not read run summary.');
    const page = (data ?? []) as SummaryRun[];
    rows.push(...page);
    if (page.length < size) return rows;
  }
  throw new Error('Summary exceeds the safety limit. Use a smaller date range.');
}

function buildServer(supabase: any) {
  const server = new McpServer({
    name: 'Garmin Run Assessment',
    version: '1.0.0',
  });

  const selectRun = 'id, activity_type, start_time_local, distance_m, duration_s, avg_hr, max_hr, import_state, activity_splits(km_index, split_sec)';

  server.registerTool('get_latest_run', {
    title: 'Get latest run',
    description: 'Use this when the user asks to assess their latest or daily run. Returns the newest non-ignored run with heart rate and available kilometre splits.',
    inputSchema: z.object({}),
    annotations: { readOnlyHint: true },
  }, async () => {
    const { data, error } = await (await scopedActivities(supabase, selectRun)).query
      .ilike('activity_type', '%running%')
      .neq('import_state', 'ignored')
      .order('start_time_local', { ascending: false })
      .limit(1);
    if (error) throw new Error(`Could not read latest run.`);
    const run = (data ?? [])[0] as Run | undefined;
    return { content: [{ type: 'text', text: JSON.stringify(run ? presentRun(run) : { message: 'No non-ignored running activities are available.' }) }] };
  });

  server.registerTool('get_runs_for_date', {
    title: 'Get runs for a date',
    description: 'Use this when the user names a date. Date is the watch-local date in YYYY-MM-DD format. Returns all non-ignored runs that day, including runs awaiting review.',
    inputSchema: z.object({ date: z.string().refine(validLocalDate, 'Use a valid date in YYYY-MM-DD format') }),
    annotations: { readOnlyHint: true },
  }, async ({ date }) => {
    const nextDate = new Date(`${date}T00:00:00Z`);
    nextDate.setUTCDate(nextDate.getUTCDate() + 1);
    const upper = nextDate.toISOString().slice(0, 10);
    const { data, error } = await (await scopedActivities(supabase, selectRun)).query
      .ilike('activity_type', '%running%')
      .neq('import_state', 'ignored')
      .gte('start_time_local', `${date} 00:00:00`)
      .lt('start_time_local', `${upper} 00:00:00`)
      .order('start_time_local', { ascending: true });
    if (error) throw new Error(`Could not read runs for the requested date.`);
    const runs = (data ?? []) as Run[];
    return { content: [{ type: 'text', text: JSON.stringify({ date_local: date, count: runs.length, runs: runs.map(presentRun) }) }] };
  });

  server.registerTool('get_run_details', {
    title: 'Get detailed run data',
    description: 'Use for in-depth analysis of a run. Pass an activity_id from a run listing to select an exact run, even when multiple runs share a date. With only a date, gets the latest non-ignored run on that watch-local date. With neither, gets the latest non-ignored run. If both are supplied, the activity must match the date. Returns decoded FIT session and lap fields with units, Garmin HR time-in-zone data and thresholds when present, plus a page of timestamped sensor/GPS records. Fetch more pages by increasing records_offset until it reaches records_total. Other FIT messages are summarized by type by default. Set include_other_messages to true to page through them.',
    inputSchema: z.object({
      date: z.string().refine(validLocalDate, 'Use a valid date in YYYY-MM-DD format').optional(),
      activity_id: z.uuid().optional().describe('Activity UUID from latest, recent, date or date-range run results'),
      records_offset: z.number().int().min(0).default(0),
      records_limit: z.number().int().min(1).max(200).default(100),
      include_other_messages: z.boolean().default(false),
      other_offset: z.number().int().min(0).default(0),
      other_limit: z.number().int().min(1).max(50).default(25),
    }),
    annotations: { readOnlyHint: true },
  }, async ({ date, activity_id, records_offset, records_limit, include_other_messages, other_offset, other_limit }) => {
    let query = (await scopedActivities(supabase, 'id, garmin_activity_id, start_time_local, activity_details(fit_data)')).query
      .ilike('activity_type', '%running%')
      .neq('import_state', 'ignored');
    if (activity_id) query = query.eq('id', activity_id);
    if (date) {
      const nextDate = new Date(`${date}T00:00:00Z`);
      nextDate.setUTCDate(nextDate.getUTCDate() + 1);
      const upper = nextDate.toISOString().slice(0, 10);
      query = query.gte('start_time_local', `${date} 00:00:00`).lt('start_time_local', `${upper} 00:00:00`);
    }
    const { data, error } = await query.order('start_time_local', { ascending: false }).order('id', { ascending: false }).limit(1);
    if (error) throw new Error(`Could not read detailed run.`);
    const run = data?.[0];
    if (!run) return { content: [{ type: 'text', text: JSON.stringify({ message: 'No non-ignored running activity is available.' }) }] };
    const detail = (Array.isArray(run.activity_details) ? run.activity_details[0] : run.activity_details) as ActivityDetail | null;
    const messages = detail?.fit_data?.messages ?? [];
    const values = (message: FitMessage) => message.fields.map((field) => ({
      name: field.name,
      value: field.value,
      ...(field.units ? { units: field.units } : {}),
    }));
    const records = messages.filter((message) => message.type === 'record');
    const laps = messages.filter((message) => message.type === 'lap').map(values);
    const sessions = messages.filter((message) => message.type === 'session').map(values);
    const other = messages.filter((message) => !['record', 'lap', 'session'].includes(message.type));
    const field = (message: FitMessage, name: string, number: number) =>
      message.fields.find((item) => item.name === name || item.name === `unknown_${number}`);
    const numericArray = (value: unknown) => Array.isArray(value)
      ? value.map(Number).filter((number) => Number.isFinite(number))
      : [];
    const timeInZone = messages.find((message) => {
      if (!['time_in_zone', 'unknown_216'].includes(message.type)) return false;
      const reference = field(message, 'reference_mesg', 0)?.value;
      const index = field(message, 'reference_index', 1)?.value;
      return (reference === 'session' || reference === 18) && Number(index ?? 0) === 0;
    });
    let heartRateZones = null;
    if (timeInZone) {
      const timeField = field(timeInZone, 'time_in_hr_zone', 2);
      const boundaryField = field(timeInZone, 'hr_zone_high_boundary', 6);
      const timeValues = numericArray(timeField?.value);
      const boundaries = numericArray(boundaryField?.value);
      const zoneTarget = messages.find((message) => message.type === 'zones_target');
      const maxHr = Number(field(zoneTarget ?? timeInZone, 'max_heart_rate', 11)?.value ?? NaN);
      const hasMaxBoundary = Number.isFinite(maxHr) && boundaries.at(-1) === maxHr;
      const zoneCount = boundaries.length - (hasMaxBoundary ? 1 : 0);
      const timeUnit = timeField?.units?.toLowerCase();
      const asSeconds = (value: number) => timeUnit === 's' || timeUnit === 'sec' || timeUnit === 'seconds'
        ? value
        : value / 1000;
      if (zoneCount > 0 && timeValues.length >= zoneCount + 1) {
        const belowSeconds = asSeconds(timeValues[0]);
        const totalSeconds = timeValues.reduce((sum, value) => sum + asSeconds(value), 0);
        const pct = (seconds: number) => totalSeconds > 0 ? Math.round(seconds / totalSeconds * 1000) / 10 : 0;
        const zones = Array.from({ length: zoneCount }, (_, index) => {
          const seconds = asSeconds(timeValues[index + 1] ?? 0) +
            (index === zoneCount - 1
              ? timeValues.slice(zoneCount + 1).reduce((sum, value) => sum + asSeconds(value), 0)
              : 0);
          return {
            zone: index + 1,
            lower_bpm: boundaries[index],
            upper_bpm: index + 1 < zoneCount ? boundaries[index + 1] - 1 : null,
            seconds: Math.round(seconds * 10) / 10,
            percent: pct(seconds),
          };
        });
        heartRateZones = {
          source: 'Garmin FIT time_in_zone',
          calculation_method: field(zoneTarget ?? timeInZone, 'hr_calc_type', 10)?.value ?? null,
          maximum_heart_rate_bpm: Number.isFinite(maxHr) ? maxHr : null,
          below_zone_1: { upper_bpm: boundaries[0] - 1, seconds: Math.round(belowSeconds * 10) / 10, percent: pct(belowSeconds) },
          zones,
        };
      }
    }
    const page = records.slice(records_offset, records_offset + records_limit).map(values);
    const result = {
      date_local: run.start_time_local,
      activity_id: run.id,
      garmin_activity_id: run.garmin_activity_id,
      details_available: messages.length > 0,
      fit_message_count: messages.length,
      sessions,
      laps,
      heart_rate_zones: heartRateZones,
      ...pageOtherMessages(other, include_other_messages, other_offset, other_limit),
      records_total: records.length,
      records_offset,
      records_limit,
      records: page,
      next_records_offset: records_offset + page.length < records.length ? records_offset + page.length : null,
    };
    return { content: [{ type: 'text', text: JSON.stringify(result) }] };
  });

  server.registerTool('get_recent_runs', {
    title: 'Get recent runs',
    description: 'Use this to compare a run against recent training. Returns up to 60 latest non-ignored runs with pace, duration, heart rate, review state, and splits when available.',
    inputSchema: z.object({ limit: z.number().int().min(1).max(60).default(14) }),
    annotations: { readOnlyHint: true },
  }, async ({ limit }) => {
    const { data, error } = await (await scopedActivities(supabase, selectRun)).query
      .ilike('activity_type', '%running%')
      .neq('import_state', 'ignored')
      .order('start_time_local', { ascending: false })
      .limit(limit);
    if (error) throw new Error(`Could not read recent runs.`);
    const runs = (data ?? []) as Run[];
    return { content: [{ type: 'text', text: JSON.stringify({ count: runs.length, runs: runs.map(presentRun) }) }] };
  });

  server.registerTool('get_runs_by_date_range', {
    title: 'Get runs by date range',
    description: 'Retrieve your non-ignored runs between inclusive watch-local dates. Use next_offset to fetch subsequent pages.',
    inputSchema: z.object({
      start_date: dateInput, end_date: dateInput,
      offset: z.number().int().min(0).default(0),
      limit: z.number().int().min(1).max(200).default(50),
    }).refine(({ start_date, end_date }) => start_date <= end_date, 'Invalid date range'),
    annotations: { readOnlyHint: true },
  }, async ({ start_date, end_date, offset, limit }) => {
    const { data, error } = await (await scopedActivities(supabase, selectRun)).query
      .ilike('activity_type', '%running%').neq('import_state', 'ignored')
      .gte('start_time_local', start_date + ' 00:00:00').lt('start_time_local', nextLocalDate(end_date) + ' 00:00:00')
      .order('start_time_local', { ascending: true }).order('id', { ascending: true })
      .range(offset, offset + limit);
    if (error) throw new Error('Could not read runs for the date range.');
    const rows = (data ?? []) as Run[];
    const more = rows.length > limit;
    return { content: [{ type: 'text', text: JSON.stringify({
      start_date, end_date, count: Math.min(rows.length, limit),
      runs: rows.slice(0, limit).map(presentRun), next_offset: more ? offset + limit : null,
    }) }] };
  });

  server.registerTool('get_monthly_run_summary', {
    title: 'Get monthly run summaries',
    description: 'Summarize your non-ignored runs by watch-local month over an inclusive date range. Includes pending and imported runs. Pace is weighted by distance.',
    inputSchema: rangeInput,
    annotations: { readOnlyHint: true },
  }, async ({ start_date, end_date }) => {
    const rows = await readSummaryRows(supabase, start_date, end_date);
    return { content: [{ type: 'text', text: JSON.stringify({
      start_date, end_date, totals: summarizeRuns(rows), months: summarizeMonths(rows),
    }) }] };
  });

  server.registerTool('get_yearly_run_summary', {
    title: 'Get yearly run summary',
    description: 'Summarize your non-ignored runs for a watch-local calendar year and compare with the previous full calendar year.',
    inputSchema: z.object({ year: z.number().int().min(1901).max(9998) }),
    annotations: { readOnlyHint: true },
  }, async ({ year }) => {
    const rows = await readSummaryRows(supabase, (year - 1) + '-01-01', year + '-12-31');
    const current = rows.filter((r) => r.start_time_local.startsWith(year + '-'));
    const previous = rows.filter((r) => r.start_time_local.startsWith((year - 1) + '-'));
    return { content: [{ type: 'text', text: JSON.stringify({
      year, current: summarizeRuns(current), previous_year: year - 1,
      previous: summarizeRuns(previous), months: summarizeMonths(current),
    }) }] };
  });

  return server;
}

const supabaseUrl = process.env.SUPABASE_URL ?? process.env.NEXT_PUBLIC_SUPABASE_URL;
if (!supabaseUrl) throw new Error('Set SUPABASE_URL before starting Garmin MCP.');
const supabasePublishableKey = process.env.SUPABASE_PUBLISHABLE_KEY
  ?? process.env.SUPABASE_ANON_KEY
  ?? process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
if (!supabasePublishableKey) {
  throw new Error('Set SUPABASE_PUBLISHABLE_KEY or SUPABASE_ANON_KEY before starting Garmin MCP.');
}

const mcpHandler = pipeline(
  [
    withOAuthProtectedResource({
      resourceServer: (request) => `${new URL(request.url).origin}/api/mcp`,
      authorizationServer: fromSupabaseUrl(supabaseUrl),
    }),
    withSupabase({
      auth: 'user',
      env: {
        url: supabaseUrl,
        publishableKeys: { default: supabasePublishableKey },
      },
    }),
  ],
  async (request, { supabase }) =>
    createMcpHandler(() => buildServer(supabase), {
      onerror: () => {
        console.error('[MCP request failed]');
      },
    }).fetch(request),
);

async function handleMcpRequest(request: Request) {
  try {
    const response = await mcpHandler(request);
    if (response.status >= 500) console.error('[MCP server error]', response.status);
    return response;
  } catch {
    console.error('[MCP middleware failed]');
    return Response.json({ error: 'MCP request failed.' }, { status: 500 });
  }
}

export const GET = handleMcpRequest;
export const POST = handleMcpRequest;
export const OPTIONS = handleMcpRequest;
