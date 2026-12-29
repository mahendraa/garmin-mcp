# Release 2 database review

No database changes have been applied. Review live policies and grants before preparing a migration.

Supabase OAuth scopes govern identity information. OAuth access tokens carry a client_id claim that RLS can use to distinguish them from direct user sessions. See https://supabase.com/docs/guides/auth/oauth-server/token-security.

## Proposed approach

Restrict OAuth writes with restrictive RLS policies while retaining existing ownership and active-member policies. A restrictive policy intersects existing permissive policies. The example below is a proposal for review only.

```sql
create policy "direct sessions update activities"
on public.activities as restrictive
for update to authenticated
using ((select auth.jwt()) ->> 'client_id' is null)
with check ((select auth.jwt()) ->> 'client_id' is null);
```

Evaluate equivalent insert, update and delete restrictions for activities, activity_splits, activity_details, garmin_connections and sync_requests according to actual grants. Inventory other tracker tables and security-definer RPCs, especially recompute_daily_mileage. Restrict function execution or check the caller inside privileged functions where appropriate. Review other OAuth integrations before restricting all OAuth clients. Service roles and worker roles require separate review.

## Read-only verification

```sql
select schemaname, tablename, policyname, cmd, roles, qual, with_check
from pg_policies
where schemaname = 'public'
  and tablename in ('activities', 'activity_splits', 'activity_details',
                    'garmin_connections', 'sync_requests')
order by tablename, policyname;

select table_name, column_name, grantee, privilege_type
from information_schema.column_privileges
where table_schema = 'public' and grantee = 'authenticated'
  and table_name in ('activities', 'activity_splits', 'activity_details',
                     'garmin_connections', 'sync_requests')
  and privilege_type in ('INSERT', 'UPDATE', 'DELETE')
order by table_name, column_name, privilege_type;

select p.oid::regprocedure as function_name, p.prosecdef as security_definer,
       p.proacl as grants
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.prosecdef
order by 1;
```

## Acceptance and rollback

Use a staging project with direct user, coach, OAuth and worker test identities. Verify OAuth writes are denied through both REST and RPC, personal MCP reads still work, normal tracker writes work and worker ingestion works. Test actual signed tokens without sharing them. SQL editor sessions can bypass RLS.

Record existing policy definitions before applying an approved migration. Roll back only the newly added restrictive policies if necessary, and suspend OAuth access if doing so would reopen writes. No production migration is included here.

## Live metadata verification

Read-only metadata queries were executed with transaction read-only mode enforced. No rows containing user data were selected and no policies were changed.

- RLS is enabled on all six reviewed tables.
- Authenticated users have UPDATE on activities.import_state, writes on Garmin connections and runners, and INSERT on sync requests.
- Existing write policies allow ownership or management where applicable. No OAuth client claim restriction was present in the reviewed policies.
- Worker policies are assigned to garmin_sync, separate from authenticated.
- Several public security-definer functions are executable by authenticated. None of the inspected function definitions contained a client_id check. This does not establish exploitability. Review authorization and effects of each callable function, including admin functions, before deployment.

## Draft migration

The adjacent release-2-proposed-rls.sql is a review draft only. It restricts writes to the six reviewed tables for all OAuth client tokens, while preserving direct session policies. Other OAuth integrations may be affected. It does not protect security-definer RPCs, other tables or privileged service roles. Review and test those paths separately before treating OAuth access as read-only.

Rollback in staging by dropping only the new direct_session_insert, direct_session_update and direct_session_delete policies for each reviewed table. Capture existing policy definitions before any approved deployment. Disabling restrictions in production can reopen writes, so suspend OAuth access first if necessary.

## Extended review and local validation

The draft now covers the six Garmin and runner tables plus profiles, groups, daily and weekly mileage, time trials and workouts. These are the public tables with authenticated write grants found in the live metadata check. All had RLS enabled. Profile UPDATE grants were limited to display_name and weekly_target_km.

The separate release-2-proposed-rpc-guards.sql draft preserves the live definitions of five administrative functions while adding OAuth guards. Mutating functions reject OAuth calls. Administrative listing functions return no rows for OAuth clients. Execution is revoked from public and anon for these functions. Existing role and ownership checks remain in place.

The table policy and RPC drafts passed synthetic PostgreSQL 16 tests in disposable local containers. These tests cover OAuth write denial, direct-session and worker updates, administrative RPC denial and anonymous execution restrictions. They do not reproduce the complete production schema or verify actual Supabase-issued tokens. The test containers were removed.

## Required staging validation

1. Compare live function definitions, grants and policies with the drafts before applying. The RPC draft contains full function definitions captured during the review and could overwrite later changes.
2. Review other OAuth integrations. The proposed policies deny writes for all OAuth clients, including clients unrelated to Garmin.
3. Apply both drafts together in a controlled staging migration after approval. Check all exposed schemas, views, RPCs and new tables for additional access paths.
4. Test real OAuth tokens against REST writes and administrative RPCs, direct tracker sessions against normal workflows, and worker ingestion. Verify personal MCP reads and coach isolation.
5. Capture the previous function definitions and ACLs for rollback as well as existing policies. Restore only through an approved change. Suspend OAuth access if rollback would reopen writes.

## Local test fixtures

Run each command group against a fresh disposable PostgreSQL instance. The fixture scripts create synthetic roles and tables and must never be run against a real project.

```sh
cat tests/sql/rls-fixture.sql docs/release-2-proposed-rls.sql tests/sql/rls-assertions.sql | psql -X -v ON_ERROR_STOP=1
cat tests/sql/rpc-fixture.sql docs/release-2-proposed-rpc-guards.sql tests/sql/rpc-assertions.sql | psql -X -v ON_ERROR_STOP=1
```

No production SQL was applied. No staging Supabase project was identified, so real-token validation remains outstanding.
