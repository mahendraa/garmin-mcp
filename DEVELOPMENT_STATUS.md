# Garmin MCP Development Status

## Current architecture

- The dedicated Garmin MCP project is a Next.js application hosted on Vercel. The MCP endpoint is `app/api/mcp/route.ts`.
- Supabase Auth supplies OAuth authentication. The MCP uses the authenticated user's Supabase client and resolves `runners.user_id` to a separate runner ID before querying activities.
- Running Tracker owns the application schema and review workflow. The Garmin sync worker is a separate project that writes activity, split and FIT detail data to Supabase.
- MCP exposes latest, date, recent, detailed, date-range, monthly and yearly run tools. Summaries are computed in the MCP server from paginated, runner-scoped Supabase reads.
- Production and `running-tracker-staging` are separate Supabase projects. Staging has the tracker schema and proposed Release 2 security transaction. Staging OAuth is enabled. The separate Vercel project garmin-mcp-staging serves https://garmin-mcp-staging.vercel.app/api/mcp. Public signup and dynamic OAuth app registration are off.

## Completed implementations and fixes

- Runner-scoped activity queries across all MCP tools, with fail-closed handling for missing user-to-runner mappings.
- Detailed FIT data, lap and heart-rate-zone reporting, with pagination for sensor records.
- Auxiliary FIT messages are summarized by type by default and paginated on request to reduce response size.
- Login redirect validation, expanded consent disclosure and reduced internal error disclosure.
- Date-range retrieval with pagination, monthly summaries, and yearly summaries with previous-year comparisons.
- Release 2 RLS and administrative RPC guard drafts, rollback script and rollout documentation.
- Staging schema created with 12 reviewed tables, RLS enabled on all 12 and the limited Garmin worker role. The redundant heart-rate migration was skipped because its columns already existed in the initial migration. Workout seed data was omitted.
- Proposed Release 2 security transaction applied successfully in staging. Production policies remain unchanged.
- Applied docs/release-2-staging-account-guard.sql in running-tracker-staging only. Verified the stored guard and execute permissions. PostgreSQL 16 synthetic account and administrative RPC tests passed. OAuth was disabled during this earlier SQL test.

## Modified files and Git status

Snapshot at the time of writing, before this document was added.

- Branch: `main`
- HEAD: `a9ceedf` — Add runner-scoped date range and training summaries
- Last verified production deployment was built from this commit.
- Modified: `docs/release-2-database-review.md`
- Untracked: `docs/release-2-production-rollback.sql`, `docs/release-2-rollout-checklist.md`, `docs/release-2-staging-setup.md`
- Untracked macOS metadata: `.DS_Store`, `app/.DS_Store`, `app/api/.DS_Store`, `app/api/mcp/.DS_Store`, `app/oauth/.DS_Store`
- This report is a new documentation file. No application code was changed for this status update.

## Pending issues and known bugs

- Production OAuth write restrictions and RPC guards remain unapplied. MCP read-only tool annotations do not enforce database permissions.
- ChatGPT is connected to the separate Garmin MCP Staging plugin as Test Runner 1 through manual OAuth registration. Both disposable accounts remain in staging. Keep public signup disabled while first signup can become admin.
- Staging account deletion is guarded. The paired drafts assume delete_my_account() exists. The production read-only review confirmed that it is absent. The revised pair preserves absence in production and guards the existing reviewed RPC where present. See docs/release-2-staging-setup.md for the RPC inventory and remaining checks.
- Staging GraphQL reported pg_graphql disabled. Recheck isolation if enabled.
- The detailed-run timeout was associated with large FIT payloads. The response was reduced, but the MCP still loads the full stored FIT JSON before pagination.
- The detailed-run tool accepts the activity UUID in staging. Production still selects by date or latest run.
- Worker retry recovery, stale request handling, historical backfill and reconciliation passed staging verification. Transactional split persistence passed staging verification. Sync health monitoring also passed staging verification and is pending production approval.
- The proposed policies affect all OAuth clients. The dashboard showed ChatGPT and Claude registrations, both dynamic. Future clients may have different requirements.

## Important technical decisions

- Keep the MCP, Running Tracker and Garmin worker as separate projects.
- Use the verified Supabase user identity to resolve the runner ID. Never assume the IDs match.
- Retain existing review-state behavior by excluding ignored activities and including pending and imported runs.
- Use watch-local dates with inclusive date ranges and deterministic ordering for pagination.
- Calculate aggregate pace from total duration and distance for rows with both metrics available. Report missing metrics explicitly.
- Use restrictive RLS policies for OAuth writes, with separate guards for privileged RPCs. Review the effect on all OAuth clients before production rollout.
- Preserve an independent backup and refresh the guarded rollback snapshot immediately before any production change.

## Testing status

- 12 Node unit tests passed during this status review.
- TypeScript checks passed with no emit and incremental output disabled.
- The production build passed before the latest deployment.
- Synthetic PostgreSQL tests passed for RLS restrictions, RPC guards, and the guarded rollout/rollback.
- Production read-only MCP checks previously succeeded for latest, recent and date queries. The detailed query previously timed out before the pagination fix.
- Claude confirmed the new summary tools work after refreshing its connector.
- Staging schema verification returned 12 tables, 12 with RLS enabled, and the worker role present. The staging security transaction returned success.
- Staging rollback tests with simulated claims passed for OAuth write denials, direct SQL controls and peer activity isolation. The initial peer visibility finding was fixed in staging. Simulated runner, coach and admin OAuth sessions passed owner isolation after the change. All 12 tables now have restrictive read policies, and excess API role grants were removed. See docs/release-2-staging-setup.md. All 36 restrictive policies were present and no synthetic identities remained. These checks preceded the live-token tests.
- Real OAuth authorization-code exchanges and all seven MCP tools passed for both same-group test runners. REST owner reads, denied mutations, cross-runner filters and direct profile edits passed. See docs/release-2-staging-setup.md.
- Live worker staging checks passed with synthetic Garmin responses. The queue finished, a second run avoided duplicate FIT downloads, and a separate real OAuth read returned five splits, 1,572 FIT messages and 1,570 records. ChatGPT interactive consent succeeded and the plugin listed seven tools.

- Expanded the paired rollback to cover all 48 policies, 11 functions and affected table, execution and default grants. The staging rehearsal rejected policy drift, restored the reconstructed baseline and rolled back the test. An independent staging check confirmed the protections and fixtures remained intact. No production access was used.

- On 31 December 2026, a read-only export of production PostgreSQL 17.12 and a separate role export without password hashes restored successfully into a network-isolated local Supabase PostgreSQL 17 container. Verification found 12 tracker tables, 56 RLS policies, 1,004 activities, 56 Auth users, two OAuth registrations and the garmin_sync role. Both archives are stored together in a private local directory. Supabase Storage file contents are outside the database export.
- Production ChatGPT (dynamic public) and Claude (dynamic confidential, client_secret_post) registrations matched the reviewed callbacks and each had one non-revoked consent. A live latest-run MCP read succeeded in ChatGPT. The project operator confirmed Claude called the production Garmin MCP tool and returned the latest run date and distance.

- Deployed activity UUID selection to the staging Garmin MCP project on 31 December 2026 (Vercel deployment `dpl_J2xPnK6J2cEbqrCuXxAFBnt3w1FM`). A live OAuth test listed two synthetic runs on the same watch-local date and selected both by UUID, returning the matching Garmin IDs and FIT distances. Date-only and latest lookups selected the later run. A matching date and UUID selected the requested run, and a mismatched pair returned no activity. The two fixtures were removed and the test grant was revoked.

- Garmin worker recovery verified against Supabase staging using the limited garmin_sync role over the session pooler and a loopback Garmin mock. Two concurrent connections verified the runner lock. The worker reclaimed an abandoned request alongside a pending request, skipped a fresh running request and rejected completion from a superseded claim. After HTTP retries exhausted on a synthetic 503, a sync retry completed both requests. A repeat pass did not duplicate activity details, splits or FIT downloads. Rejected credentials ended the request without a sync retry. The staging fixtures and temporary worker password were removed. The worker change needs no database migration. Workers must use a direct or session pooler connection and older workers must stop before rollout.

- Garmin worker historical reconciliation and backfill passed live staging CLI verification with the limited database role and a loopback Garmin mock. The read-only audit identified a missing run, a changed imported run, a stored-only run, and FIT and split gaps. Backfill processed the inclusive date boundaries, corrected the imported summary without changing review state, filled FIT and split gaps and left the stored-only, out-of-range and peer rows intact. A repeat pass made no writes or FIT downloads and the normal cursor and pending request were unchanged. Synthetic fixtures and the temporary worker password were removed. Local worker tests passed (15 passed, six optional local database cases skipped). No schema changes were required.

- Transactional split persistence passed live staging verification with the limited worker role and a loopback Garmin mock. A real check-constraint failure during initial persistence left zero split rows, kept decoded FIT detail and retained the sync cursor. The next pass recovered all five splits for the older run even though a newer activity was also present. A repeat did not download FIT again. A failed replacement kept all prior splits, and a successful shorter replacement removed obsolete rows. The peer runner was unchanged. Synthetic fixtures and the temporary worker password were removed. No schema changes were required.

- Garmin worker health monitoring passed live staging verification using the limited database role and a loopback Garmin mock. The read-only `--health-check` command ran without a Garmin API key. It flagged stale last success, overdue pending work and a stale running claim, then reported a failed Garmin authentication. Successful worker recovery refreshed the last success, cleared the health reasons and returned exit 0 while preserving historical terminal requests. A database connection failure returned exit 2 without exposing connection details. Docker Compose now polls the probe every minute. Synthetic fixtures and the temporary worker password were removed. No schema changes were required.

- macOS Finder metadata is excluded from Git. The reviewed Markdown documentation is tracked separately from the rollout SQL, test fixtures and application changes.

## Next steps in priority order

1. Hold production. See docs/release-2-production-readiness.md for the 30 December read-only comparison. The missing delete_my_account() baseline is supported. Both baselines passed synthetic PostgreSQL 19.0 rehearsals using the standalone rollout and rollback transactions. Each added 48 policies, refused rollback after policy drift and restored the original security metadata. The 10-function case preserved the absent RPC and exercised implicit PUBLIC execution restoration for list_runner_access(). The 11-function case rejected an OAuth call to the existing account RPC. The isolated fixtures were built from repository migrations and were not copies of the hosted PostgreSQL 17 databases.
2. Retain the verified independent backup and refresh it before any approved production change.
3. Refresh the OAuth inventory and confirm integration ownership and compatibility with the proposed restrictions. Prepare containment and obtain explicit approval before production changes.
4. Preserve both staging runners and the separate ChatGPT plugin. If repeating ingestion, provision a fresh temporary worker credential.
5. Activity ID lookup passed staging verification. Keep any production deployment on hold pending approval.
6. The worker recovery, historical sync, atomic splits and health monitoring changes passed staging verification. Keep production deployment on hold pending approval.
