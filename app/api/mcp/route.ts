import { createMcpHandler, McpServer } from '@modelcontextprotocol/server';
import { pipeline } from '@supabase/middleware';
import { fromSupabaseUrl, withOAuthProtectedResource, withSupabase } from '@supabase/server';
import { z } from 'zod';

type Split = { km_index: number; split_sec: number };
type FitField = { name: string; value: unknown; units?: string | null };
type FitMessage = { type: string; fields: FitField[] };
type ActivityDetail = { fit_data?: { messages?: FitMessage[] } };
type Run = {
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

function buildServer(supabase: any) {
  const server = new McpServer({
    name: 'Garmin Run Assessment',
    version: '1.0.0',
  });

  const selectRun = 'activity_type, start_time_local, distance_m, duration_s, avg_hr, max_hr, import_state, activity_splits(km_index, split_sec)';

  server.registerTool('get_latest_run', {
    title: 'Get latest run',
    description: 'Use this when the user asks to assess their latest or daily run. Returns the newest non-ignored run with heart rate and available kilometre splits.',
    inputSchema: z.object({}),
    annotations: { readOnlyHint: true },
  }, async () => {
    const { data, error } = await supabase.from('activities')
      .select(selectRun)
      .ilike('activity_type', '%running%')
      .neq('import_state', 'ignored')
      .order('start_time_local', { ascending: false })
      .limit(1);
    if (error) throw new Error(`Could not read latest run: ${error.message}`);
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
    const { data, error } = await supabase.from('activities')
      .select(selectRun)
      .ilike('activity_type', '%running%')
      .neq('import_state', 'ignored')
      .gte('start_time_local', `${date} 00:00:00`)
      .lt('start_time_local', `${upper} 00:00:00`)
      .order('start_time_local', { ascending: true });
    if (error) throw new Error(`Could not read runs for ${date}: ${error.message}`);
    const runs = (data ?? []) as Run[];
    return { content: [{ type: 'text', text: JSON.stringify({ date_local: date, count: runs.length, runs: runs.map(presentRun) }) }] };
  });

  server.registerTool('get_run_details', {
    title: 'Get detailed run data',
    description: 'Use for in-depth analysis of a run. With no date, gets the latest non-ignored run; with a date, gets the latest non-ignored run on that watch-local date. Returns decoded FIT session and lap fields with units, plus a page of timestamped sensor/GPS records. Fetch more pages by increasing records_offset until it reaches records_total.',
    inputSchema: z.object({
      date: z.string().refine(validLocalDate, 'Use a valid date in YYYY-MM-DD format').optional(),
      records_offset: z.number().int().min(0).default(0),
      records_limit: z.number().int().min(1).max(200).default(100),
    }),
    annotations: { readOnlyHint: true },
  }, async ({ date, records_offset, records_limit }) => {
    let query = supabase.from('activities')
      .select('garmin_activity_id, start_time_local, activity_details(fit_data)')
      .ilike('activity_type', '%running%')
      .neq('import_state', 'ignored');
    if (date) {
      const nextDate = new Date(`${date}T00:00:00Z`);
      nextDate.setUTCDate(nextDate.getUTCDate() + 1);
      const upper = nextDate.toISOString().slice(0, 10);
      query = query.gte('start_time_local', `${date} 00:00:00`).lt('start_time_local', `${upper} 00:00:00`);
    }
    const { data, error } = await query.order('start_time_local', { ascending: false }).limit(1);
    if (error) throw new Error(`Could not read detailed run: ${error.message}`);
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
    const page = records.slice(records_offset, records_offset + records_limit).map(values);
    const result = {
      date_local: run.start_time_local,
      garmin_activity_id: run.garmin_activity_id,
      details_available: messages.length > 0,
      fit_message_count: messages.length,
      sessions,
      laps,
      other_messages: other,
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
    const { data, error } = await supabase.from('activities')
      .select(selectRun)
      .ilike('activity_type', '%running%')
      .neq('import_state', 'ignored')
      .order('start_time_local', { ascending: false })
      .limit(limit);
    if (error) throw new Error(`Could not read recent runs: ${error.message}`);
    const runs = (data ?? []) as Run[];
    return { content: [{ type: 'text', text: JSON.stringify({ count: runs.length, runs: runs.map(presentRun) }) }] };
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
      onerror: (error) => {
        const diagnostic = error instanceof Error
          ? `${error.name}: ${error.message}`
          : String(error);
        console.error(`[MCP request failed] ${diagnostic}`);
      },
    }).fetch(request),
);

async function handleMcpRequest(request: Request) {
  try {
    const response = await mcpHandler(request);
    if (response.status >= 500) {
      const responseBody = await response.clone().text();
      console.error(`[MCP returned ${response.status}] ${responseBody.slice(0, 1500)}`);
    }
    return response;
  } catch (error) {
    const diagnostic = error instanceof Error
      ? `${error.name}: ${error.message}`
      : String(error);
    // Emit a plain string so Vercel Runtime Logs capture the failure reliably.
    console.error(`[MCP middleware failed] ${diagnostic}`);
    return Response.json(
      { error: 'MCP request failed.', diagnostic },
      { status: 500 },
    );
  }
}

export const GET = handleMcpRequest;
export const POST = handleMcpRequest;
export const OPTIONS = handleMcpRequest;
