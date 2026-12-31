# Release 2 production readiness — 30 December 2026

**Decision — hold deployment.** The current SQL would abort because production has 10 of the 11 functions required by the paired migration. The other release blocker is the absence of a verified, recoverable backup. Production was inspected only. No deployment, permission change, account mutation, token exchange, backup or restore was performed.

## Evidence and scope

The Running Tracker and worker configurations both identify [running_tracker](https://supabase.com/dashboard/project/xgxqlqukoghudciuyfaz) (xgxqlqukoghudciuyfaz). The reference and project name were checked in the dashboard. Staging is running-tracker-staging (smopmjkpjnrymkskpflz). Production and staging catalog comparisons used BEGIN READ ONLY and ROLLBACK. The transaction reported read-only mode on. Checks covered schema metadata, normalized grant and policy comparisons, and aggregate OAuth consent metadata. They did not fetch runner records or test production mutations.

### Database comparison

| Area | Live finding | Consequence |
| --- | --- | --- |
| Platform | PostgreSQL 17.12 in both projects, postgres session, no garmin_r2_backup schema | Version and snapshot-name prerequisites pass. The private snapshot does not exist yet. |
| Public schema | Same 12 postgres-owned ordinary tables, RLS enabled everywhere and no forced RLS. No additional public views, materialized views, foreign or partitioned tables appeared. | Column definitions and defaults, constraints, index definitions and non-internal trigger definitions matched by normalized catalog fingerprint. |
| Policies | Same 56 baseline policies by name, roles, command, permissiveness and predicate fingerprint. Production has zero release policies. Staging has 36 restrictive writes and 12 restrictive reads. | No release-name collisions. Production does not yet enforce these OAuth restrictions. |
| Functions | 22 public functions in production, 23 in staging. All 22 shared signatures and metadata matched as a set. Ten targeted originals matched the rollout body fingerprints. The other 12 shared bodies matched staging. | **Blocker.** public.delete_my_account() is absent. No other production public function named for deletion or containing the reviewed auth.users deletion pattern was found except admin_delete_member(uuid,text). The Edge Functions dashboard showed no deployed functions. |
| Function permissions | list_runner_access() has a null ACL with effective PUBLIC execution, including anon. In staging its explicit grant is restricted to postgres and authenticated. Other shared execution ACLs matched. No unexpected API grantor or grant option appeared. | The rollout restricts this existing grant. Execution alone does not prove anonymous data access. Rollback must preserve the prior effective grant. |
| Table privileges | anon and authenticated each hold TRUNCATE, TRIGGER, REFERENCES and MAINTAIN on every table. All 96 entries are ordinary owner grants. Remaining table ACLs and all 34 explicit column ACL entries matched staging. No API role has a column-level REFERENCES grant. | These are the expected revocation targets. Catalog grants alone do not prove the operations are exposed by HTTP. |
| Default privileges | postgres grants those four privileges by default to both API roles for public tables. Staging removed them. The managed supabase_admin defaults match across projects and still grant broad privileges. | The paired change only updates the postgres defaults. Recheck future tables created by other owners. |
| Worker and service roles | garmin_sync has login, NOINHERIT, no superuser, role creation, database creation or RLS bypass. Five worker policies cover activities, activity_details, activity_splits, garmin_connections and sync_requests. Service role retains RLS bypass. No additional inherited memberships or public-schema CREATE appeared for the four reviewed roles. | Worker table and column grants match staging. No production ingestion was triggered. |
| API surfaces | Data API enabled. public and graphql_public listed. Automatic exposure of new tables off. pg_graphql absent. The UI reported 0/12 tables and 0/22 functions exposed despite catalog grants. | Do not treat counters as enforcement evidence. Staging showed a similar discrepancy and its HTTP reads worked. Production data-plane authorization was not exercised. |

The ten matched originals were admin_assign_member, admin_delete_member, admin_member_emails, list_runner_access, set_runner_access, can_access_runner, can_manage_runner, can_manage_group, runner_account_active and my_accessible_groups.

### Missing account RPC

The rollout counts 11 targeted functions before applying policies, resolves delete_my_account() by exact signature, checks its original body and ACL, and expects 11 guards after rollout. It cannot run unchanged. The tracker repository contains supabase/migrations/0006_delete_own_account.sql and app/delete-account/page.tsx calls this RPC directly. The deployed UI was not exercised.

Resolve whether self-deletion belongs in this release with the tracker owner. The narrowest security-only change is to support the missing-function baseline explicitly, without creating a new deletion capability. If self-deletion is required, review that behavior separately, add it with the OAuth guard already in place, and ensure the rollback restores absence when it was absent before rollout. Never apply the unguarded migration to make preflight pass. Rehearse the selected pair against a matching isolated baseline, including the implicit PUBLIC grant on list_runner_access. Keep the 11-function staging case covered.

## OAuth integrations

[OAuth Server](https://supabase.com/dashboard/project/xgxqlqukoghudciuyfaz/auth/oauth-server) and dynamic registration were enabled. [OAuth Apps](https://supabase.com/dashboard/project/xgxqlqukoghudciuyfaz/auth/oauth-apps) and the non-deleted client inventory agreed on two registrations. Both had one non-revoked consent each with openid, profile, email, phone and offline_access. A consent record does not establish a live token, client ownership or current usage.

| Registration | Type | Client ID | Callback |
| --- | --- | --- | --- |
| ChatGPT | Dynamic public | 537f3095-94ef-464f-bbf4-c11131674e21 | https://chatgpt.com/connector/oauth/tsm9Isy6ErRe |
| Claude | Dynamic confidential, client_secret_post | ba7fdd6c-c3f1-488c-b994-474174639fa9 | https://claude.ai/api/mcp/auth_callback |

The [configured consent page](https://garmin-mcp-fuel-track1.vercel.app/oauth/consent) returned HTTP 200. Both [team alias metadata](https://garmin-mcp-fuel-track1.vercel.app/api/mcp/oauth-protected-resource) and [project alias metadata](https://garmin-mcp-eta-nine.vercel.app/api/mcp/oauth-protected-resource) returned HTTP 200 with the matching resource origin and production [issuer discovery](https://xgxqlqukoghudciuyfaz.supabase.co/auth/v1/.well-known/openid-configuration). No sign-in or consent flow was started.

The staging ChatGPT test used a manual public client. It does not verify the production dynamic clients or Claude's confidential exchange. Confirm registration ownership, owner-only read requirements, group and team workout restrictions, absence of write dependencies and session containment for both integrations. Test the confidential client flow in isolation. Recheck the client inventory immediately before rollout because dynamic registration remains open.

## Recovery and release gates

The [scheduled backup page](https://supabase.com/dashboard/project/xgxqlqukoghudciuyfaz/database/backups/scheduled) reported that project backups are excluded on this Free plan. [Point-in-time recovery](https://supabase.com/dashboard/project/xgxqlqukoghudciuyfaz/database/backups/pitr) showed an upgrade requirement and no restore point. No independent database dump, restore test or scheduled backup evidence was identified in the checked local project, development and common download/document locations. An off-device backup may exist. Its location, timestamp, coverage and restorability are unverified.

Before requesting production approval, obtain a protected independent backup with a verified restore on an isolated target, resolve the function mismatch and rehearse the revised pair, confirm both OAuth consumers, and refresh the full inventory. The paired metadata snapshot cannot recover data. Keep production on hold until all gates in [the rollout checklist](release-2-rollout-checklist.md) are met.
