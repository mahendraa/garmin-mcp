# Garmin MCP

Standalone read-only MCP server for assessing Garmin runs from ChatGPT and Claude. It is separate from both the Running Tracker app and the Garmin sync worker. The app reads through Supabase using the signed-in user's access token, so Running Tracker's existing row-level security controls which runner data can be returned.

## Tools

- `get_latest_run`: newest run that is not ignored.
- `get_runs_for_date`: one watch-local date (`YYYY-MM-DD`).
- `get_recent_runs`: up to 60 recent runs for comparison.
- `get_run_details`: decoded session/lap fields and paginated timestamped FIT records for detailed analysis.

Summary tools return distance, duration, calculated average pace, heart rate, review state, and per-km splits when stored. `get_run_details` returns decoded FIT fields and units, including laps, Garmin HR time-in-zone data when present, and timestamped records; pass the `activity_id` UUID from a run listing to select an exact run or use a date to select that day’s latest run. Use its offsets to page through larger activities. It does not write to the database. Ignored runs are excluded. A `new` review state means the activity is still waiting in Running Tracker's review panel.

## Local setup

1. Copy `.env.example` to `.env.local`.
2. Set `NEXT_PUBLIC_SUPABASE_URL`, `SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, and `SUPABASE_ANON_KEY` from the Running Tracker Supabase project. These are the public URL and anon/publishable key; do not use a database password or service-role key.
3. Set `MCP_PUBLIC_URL=http://localhost:3000` for local development.
4. Run `npm install`, then `npm run dev`.

The MCP endpoint is `http://localhost:3000/api/mcp`. Supabase OAuth Server must be enabled for end-to-end MCP authorization.

## Vercel and Supabase setup

1. Create a dedicated Vercel project from this repository and deploy it. Set the Supabase project URL and public anon/publishable key in Vercel for both browser and server variable names above. The MCP OAuth metadata derives its public endpoint origin from the incoming Vercel request.
2. In Supabase Dashboard → Authentication → OAuth Server, enable OAuth 2.1 and Dynamic Client Registration. Set the authorization path to `/oauth/consent` and the Site URL to the exact Vercel origin.
3. Confirm the Supabase project uses an asymmetric JWT signing key (ES256 or RS256), as required by the server middleware.
4. Add `https://<your-vercel-domain>/oauth/consent` to the Supabase project's allowed redirect URLs if the dashboard requires it.
5. Add the MCP endpoint `https://<your-vercel-domain>/api/mcp` to ChatGPT as a custom MCP server and to Claude as a custom connector. Complete the Supabase sign-in and approve the requested access.

When enabling Dynamic Client Registration, review the OAuth clients and grants in Supabase periodically. Each client still requires the signed-in user to approve access.

## Environment variables

| Name | Purpose |
| --- | --- |
| `NEXT_PUBLIC_SUPABASE_URL` | Running Tracker Supabase project URL for the consent/login pages |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | Public anon/publishable key for browser sign-in |
| `SUPABASE_URL` | Same Supabase project URL for server middleware |
| `SUPABASE_ANON_KEY` | Same public anon/publishable key for server middleware |
