# Release 2 staging setup

The Supabase dashboard showed running-tracker-staging healthy with no migrations. Its project reference is smopmjkpjnrymkskpflz. Check the project name and reference before every staging operation.

## Schema sequence

Use the Running Tracker repository's supabase/migrations files in filename order from 0001 through 0014. They establish the tracker schema, permissions, Garmin sync tables, worker role and review workflow.

Add garmin-service/supabase/0014_garmin_activity_details.sql after the tracker migrations. This is a separate migration with a colliding number. The tracker 0014 is the review workflow and must also be included. Review differences between the repositories' copies of 0012 and 0013 before choosing the tracker copies. Do not run both copies.

The worker role migration creates a login role without a password. If a staging worker is needed, set a unique staging credential through a secure channel. Never reuse production credentials or commit passwords.

## Security validation

1. Confirm the target is the new staging project. Review the migration SQL before applying it.
2. Apply the tracker migrations and the additional activity-details migration in staging only. Verify tables, RLS, grants and functions.
3. Apply the proposed RLS and administrative RPC guards and the staging account guard after reviewing the target definitions. Check exposed schemas, views, grants and invoker writes.
4. After explicit approval, enable the OAuth server in staging. Configure a separate staging MCP deployment and its consent URL, using only staging configuration.
5. Create two disposable test users, mapped to distinct runners. Add synthetic activities. Configure the normal tracker test workflow.
6. Test real OAuth tokens for read access, denied writes and denied administrative RPCs.
7. Verify direct tracker edits and worker ingestion. Test cross-runner isolation with the two test accounts. Test rollback in staging and inspect resulting grants and policies.

## Boundaries

The original security transaction and the subsequent account guard have been applied in staging only. Do not repeat these steps on the current staging database. Do not use production connection settings for staging. OAuth configuration and a separate staging deployment need explicit review before security-sensitive access is created. Do not share passwords, tokens, private keys or service-role keys in chat.

## Authenticated public RPC review

The staging catalog returned 22 public functions executable by authenticated. Classification uses the tracker migrations and live definer flags. A client_id reference alone does not prove enforcement.

- Five administrative definers already referenced client_id. These are admin_assign_member, admin_delete_member, set_runner_access, admin_member_emails and list_runner_access.
- The delete_my_account body matched tracker migration 0006. Applied release-2-staging-account-guard.sql once. The catalog confirmed the guard precedes the original identity check, security definer remains enabled, anonymous execution is denied and authenticated execution remains granted.
- assign_runner_group and handle_new_user are trigger functions.
- The remaining definers read role, membership or group data. These are can_access_runner, can_manage_group, can_manage_runner, is_active_member, is_admin, is_coach, my_accessible_groups, my_group_id, my_role, owns_runner and runner_account_active. Check group visibility separately from MCP runner scoping.
- splits_valid is a validator. The invoker functions review_garmin_activity and recompute_daily_mileage rely on caller permissions and RLS. Verify unchanged rows under OAuth even if an invocation returns success.

Run only in a fresh disposable PostgreSQL database from the MCP repository root with the tracker checkout alongside it.

```sh
cat tests/sql/rpc-fixture.sql ../running-tracker/supabase/migrations/0006_delete_own_account.sql docs/release-2-proposed-rpc-guards.sql tests/sql/rpc-assertions.sql docs/release-2-staging-account-guard.sql tests/sql/account-assertions.sql | psql -X -v ON_ERROR_STOP=1
```

The fixture simulates claims. Real OAuth checks remain pending. The staging patch requires the original body and deliberately fails on reapplication.

## Staging permission checks, 2026-12-30

Target running-tracker-staging (smopmjkpjnrymkskpflz). No persistent database changes. Tests used SET LOCAL ROLE authenticated and transaction-local request.jwt.claims with two generated user IDs. The signup trigger created runners. Both profiles were set to active runner for the peer checks. Transactions rolled back and a final check found zero test identities.

### Results

- All 12 public tables had RLS and three restrictive authenticated policies each. INSERT checks, UPDATE visibility and checks, and DELETE visibility require a null client_id. No views or materialized views in public or graphql_public. The GraphQL wrapper runs as invoker.
- Simulated OAuth could read both own activities and could not read the peer activity. Updating import_state affected no rows. review_garmin_activity rejected the review and recompute_daily_mileage hit RLS with an imported run present. A privileged check confirmed no mileage or review mutation. Direct claims imported the 2 km run and produced 5 km including the existing 3 km run.
- OAuth could not create, pause or remove a connection, enqueue a sync, edit display_name or delete the account. Direct connection, queue and profile controls succeeded. With an admin profile the three administrative write RPCs raised the expected permission error and both list functions returned no rows.
- **Initial read scope finding (fixed below).** Same-group peer runners, profiles, daily_mileage and weekly_mileage rows were visible with simulated runner OAuth claims. Decide whether OAuth must be owner-only across tracker tables and helpers, including coach and admin sessions. Preserve intentional direct tracker sharing. Retest with real tokens before release.

### Permission findings and remaining checks

- Both anon and authenticated initially had TRUNCATE, TRIGGER and REFERENCES on all 12 public tables. Neither has public schema CREATE or role-level BYPASSRLS. No inherited role memberships were found for these roles or garmin_sync. The staging follow-up below supersedes these initial grants. No destructive privilege was exercised and API reachability of these operations was not demonstrated.
- The Data API settings showed both public and graphql_public schemas, automatic new table exposure off, and counters of 0/12 tables and 0/23 functions exposed despite effective database grants. Verify actual HTTP access with staging credentials. Do not change exposure based on counters alone.
- Worker policies cover garmin_connections, activities, activity_splits, activity_details and sync_requests. The SQL editor role cannot SET ROLE garmin_sync. Actual worker ingestion requires a separate staging worker session. No role memberships or credentials were changed.
- Pending real-token REST, GraphQL and MCP tests, including peer isolation and direct tracker controls. Production remains outside the scope of these results.


## Staging follow-up — owner reads and privilege changes

Applied release-2-staging-owner-reads.sql to running-tracker-staging only after a rollback rehearsal. Do not reapply. The migration requires the reviewed helper fingerprints and PostgreSQL support for MAINTAIN. The expanded paired rollback now covers this change for future deployments.

- The 12 restrictive SELECT policies apply to authenticated sessions with a non-null client_id. Profiles and runners use the verified user ID. Runner data uses owns_runner, and splits and FIT details require an owned parent activity. Groups and team workouts have no individual owner, so OAuth cannot read them. Existing direct tracker permissions still apply without client_id.
- Five definer helpers now limit OAuth membership and access checks to self or deny management and group listings. The direct branches retain the original logic.
- Revoked TRUNCATE, TRIGGER, REFERENCES and MAINTAIN for anon and authenticated across the 12 tables and from postgres public-schema table defaults. Excess role/table pairs dropped from 24 to zero. All tracker tables belong to postgres. Managed supabase_admin defaults are outside the editor role's authority. Recheck grants if that role creates tables.
- Ran tests/sql/staging-owner-reads.sql after commit. Simulated OAuth claims passed owner checks for runner, coach and admin. Direct group reads, management access and activity import succeeded. Fixture user count returned to zero. Worker grant and policy fingerprint stayed bb8baec77bbf2e7befecf4f4ecb5c203. This verifies catalog stability only. Live worker ingestion and real-token API tests remain pending.

## Live OAuth verification — 2026-12-30

The separate Vercel project fuel-track1/garmin-mcp-staging deployed code from a9ceedf (deployment dpl_2XfG3jCm4AdVesWaJuwbV9gWh7oY). Only app, lib, package files and tsconfig were exported. Browser and server configuration use the staging URL and publishable key. The existing Garmin MCP project was not linked or redeployed.

- Site URL https://garmin-mcp-staging.vercel.app and authorization path /oauth/consent. The consent page returned 200. Anonymous /api/mcp returned 401 and /api/mcp/oauth-protected-resource advertised the correct staging issuer.
- Staging OAuth enabled. Public signup disabled with approval because handle_new_user promotes the first signup when no admin exists. Dynamic registration off. A manually registered public test client used http://127.0.0.1:43871/callback, openid scope and S256 PKCE. No client secret was required.
- Used two confirmed synthetic accounts with active runner roles in the same group. Each owned one new run, respectively 1 km on January 2 and 2 km on January 3, 2026. Each had split, empty FIT, daily and weekly data. The test authenticated each account, checked the authorization redirect, fetched consent details, approved via Supabase Auth API, checked state and exchanged the code. Verified issuer, subject, role and client_id. This exercised real OAuth tokens without interactive browser clicks.
- Both tokens passed initialization and all seven MCP tools. Latest, detail, recent, date range, monthly and yearly outputs matched the owner. Requests for the peer date returned zero runs. Large FIT performance was outside this test.
- REST returned only owned runner, profile, activity, split, FIT and mileage rows. Explicit peer filters and group reads returned no rows. OAuth activity and profile updates affected zero rows, review returned P0001, a daily mileage insert returned 403/42501 and two administrative lists were empty. Direct sessions saw both same-group runners and successfully edited and restored their own profile. REST and RPC access is confirmed despite the earlier dashboard counters.
- GraphQL returned an extension-disabled error for both tokens. No GraphQL configuration was changed. Live worker ingestion, tracker UI and interactive third-party onboarding remain separate checks.

## Live worker and interactive ChatGPT follow-up — 2026-12-30

[Garmin MCP Staging in ChatGPT](https://chatgpt.com/plugins/plugin_asdk_app_6b350e94f9ec8191a64a369132f69e35) is connected as Test Runner 1. A separate manual public client named ChatGPT Garmin MCP Staging uses the exact ChatGPT callback. The consent screen requested openid, email and offline_access. ChatGPT confirmed connection and displayed all seven tools. Dynamic OAuth registration and public signup stayed disabled. Both synthetic accounts remain. Only Runner 1 needed a password reset. Temporary login files were removed.

The real garmin-service worker ran locally twice with --once using psycopg, the staging session pooler, Supabase CA verification (verify-full) and the limited garmin_sync login. The Garmin endpoint was a loopback mock with a generated FIT file. No personal Garmin key or real activity was used. The staging connection for Runner 1 remains for repeat tests. The role password was initially null, set temporarily with a 30-minute expiry, then cleared and verified null. No background worker was deployed.

- The request finished as done. Activity 790034 on 2026-12-29 remained new with 5.23 km, five splits and one FIT detail row. The synthetic file triggered developer-field and CRC warnings. No detail or split errors were reported.
- A repeat pass updated the same activity and made no second FIT download. Runner 2's activity ID and update timestamp did not change.
- An independent OAuth session called the deployed MCP to verify distance, splits, 1,572 messages, 1,570 records, distinct five-record pages at offsets 0 and 5, and zero results for Runner 2's date. That direct test session was signed out locally. No prompt was submitted to ChatGPT.


## Rollback rehearsal — 2026-12-30

Executed tests/sql/staging-release-2-rollback.sql as one transaction in running-tracker-staging (smopmjkpjnrymkskpflz). Staging was already hardened. No complete historical snapshot existed. The test reconstructed function bodies from tracker migrations 0006, 0007, 0009, 0010 and 0011, then varied explicit and PUBLIC execution grants and omitted one anonymous table privilege to test asymmetric restoration. This is a simulated baseline, not a production snapshot.

1. Captured the live staging catalog in temporary storage. Rebuilt the baseline and applied the paired rollout body inside the same outer transaction. The resulting security metadata matched the original hardened staging catalog.
2. Changed the activities owner policy to allow all rows inside a nested test. Rollback refused the drift. The nested exception handler reverted the test change.
3. Ran the matching restore body. PostgreSQL reported PASS, 11 functions restored and zero release policies remaining inside the test. The catalog matched the reconstructed baseline, including ACLs and default privileges. The private snapshot schema was removed.
4. The outer ROLLBACK discarded the entire rehearsal. A separate query confirmed 12 owner policies, 36 write policies, 11 guarded definers, zero excess table or postgres default grants for the API roles, and no backup schema. Both disposable runners remained. The worker request was done and the synthetic activity was present once.

Run node --test tests/release-2-pair.test.mjs to check that the rehearsal still contains the paired SQL bodies. This text check supplements the live database rehearsal. Rehearse again after changes. No OAuth, deployment or worker settings were changed during the test.
