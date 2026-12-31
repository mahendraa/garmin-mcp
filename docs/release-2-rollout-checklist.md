# Release 2 readiness and rollback

**Hold production.** The [30 December read-only review](release-2-production-readiness.md) found 10 of the 11 targeted functions. Production lacks public.delete_my_account(). The revised pair accepts both reviewed baselines and passed an isolated synthetic rehearsal for each. The independent backup restore, rehearsal on the restored production database, and both live OAuth reads on the current production baseline have passed. Release 2 remains on hold pending the remaining checks and explicit production approval.

## Verification recorded on 31 December 2026

On 31 December 2026, a read-only export of production PostgreSQL 17.12 and a separate role export without password hashes restored successfully into a network-isolated local Supabase PostgreSQL 17 container. Verification found 12 tracker tables, 56 RLS policies, 1,004 activities, 56 Auth users, two OAuth registrations and the garmin_sync role. Both archives are stored together in a private local directory. Supabase Storage file contents are outside the database export.

Production ChatGPT (dynamic public) and Claude (dynamic confidential, client_secret_post) registrations matched the reviewed callbacks and each had one non-revoked consent. A live latest-run MCP read succeeded in ChatGPT. The project operator confirmed Claude called the production Garmin MCP tool and returned the latest run date and distance. These checks establish that both connectors can read the current production baseline.

### Release 2 rehearsal on the production restore

- Reapplied the standalone rollout as postgres on a fresh, network-isolated Supabase PostgreSQL 17 restore. The rollout installed 48 restrictive policies and guarded 10 functions. The account deletion RPC remained absent.
- Simulated the authenticated JWT claims for each of the two registered production client IDs and its consenting user from the restored database. Both could resolve their own runner and read eligible runs. Peer activities, groups and workouts were hidden. No visible split or detail row belonged to a hidden activity. An OAuth attempt to update the user's profile affected zero rows, the runner access RPC returned no rows, and the equivalent direct session could edit the profile. The checks ran inside a transaction that was rolled back.
- The standalone rollback verified and restored the original security metadata, including 56 public schema policies, and removed the private rollout snapshot. The account deletion RPC remained absent.
- The rehearsal verifies database authorization for both client identities. The live connector checks above used the current production policies. See the live staging OAuth and MCP checks below for verification through a separate test environment.

## Scope of the paired transactions

| Change | Rollback behavior |
| --- | --- |
| 36 restrictive write policies and 12 owner-only SELECT policies | Remove the 48 release policies only after comparing all public policy definitions, commands, roles and predicates with the recorded post-rollout state. Existing RLS and unrelated policies must match. |
| Five administrative functions and delete_my_account when present | Restore exact pre-rollout definitions and changed execution grants, including the distinction between PUBLIC and direct grants. |
| can_access_runner, can_manage_runner, can_manage_group, runner_account_active and my_accessible_groups | Restore the original five helper definitions. Check function identities, owners and grants. |
| TRUNCATE, TRIGGER, REFERENCES and MAINTAIN | Restore only privileges actually removed from anon and authenticated on the 12 tables and postgres-owned public-schema table defaults. Preserve column grants, worker access and service grants. |

The rollout stores metadata in garmin_r2_backup.snapshot inside its transaction. Its two rows describe the same database before and after the release. The schema is owned by postgres, has no API role access and must stay outside exposed schemas. Keep it intact while rollback is possible. Store an independent protected export as well. The rollback compares the live catalog with the after row, restores the before row, checks equality and removes the backup objects only on success. No runner data is backed up by these scripts.

## Before seeking production approval

1. Verify the production project reference independently. Review release-2-readiness.sql in a read-only session and archive all result sets privately. Compare the 10 complete production function definitions, owners, ACLs, column grants, all table policies, role memberships, views and exposed schemas against the reviewed baseline. Confirm PostgreSQL 17 or newer, 12 postgres-owned RLS tables, no prior backup schema or release policies, and no unexpected inherited privileges. The script checks body fingerprints but manual review must include signatures and function settings. Check managed supabase_admin defaults separately.
2. Inventory every OAuth client by registered ID, callback, and owner. Previously observed ChatGPT and Claude registrations were dynamic. Confirm each client tolerates owner-only reads, hidden groups and workouts, and no writes even for coaches and admins. Verify the verified-token client_id claim and direct-session behavior for each relevant integration. Resolve deviations before rollout.
3. Review the completed rehearsal on the isolated production restore. Repeat it if production schema or grants have changed. Verify the remaining integration paths with the release policies in a reachable test environment, including direct tracker login, group workflows, worker ingestion, both runner identities, REST and the MCP tools through ChatGPT and Claude. GraphQL was disabled in staging. Test it separately if exposed on the target.
4. Retain the verified independent backup and refresh it before the approved rollout. Verify the refreshed restore. Record the existing OAuth, signup, callback, Data API, worker and deployment settings without secrets. Agree on maintenance and OAuth containment steps and obtain explicit production approval. Freeze concurrent schema and privilege changes for both rollout and rollback.

## Preflight review on 31 December 2026

| Check | Result |
| --- | --- |
| Production catalog refresh | Ran the readiness inventory over a certificate-verified read-only connection to the expected production project. The 12 public tables, 56 baseline RLS policies, 22 public functions (10 rollout targets), function definitions, table and column grants, default grants and reviewed role memberships matched the rehearsed restore after normalizing display order. Production is on PostgreSQL 17.12 and the restore used 17.6. Production had no paired snapshot schema or Release 2 policies. |
| OAuth inventory and GraphQL | The only two non-deleted registrations were ChatGPT (dynamic public) and Claude (dynamic confidential, client_secret_post). Both IDs and callbacks matched the reviewed inventory and each had one non-revoked consent. No pg_graphql extension was installed in production, and staging previously returned the extension-disabled response. |
| Staging integration evidence | ChatGPT staging returned successful responses from all seven MCP tools across the live checks. The project operator reported the Claude staging connector working. Prior Release 2 staging checks exercised real OAuth REST and RPC reads, peer isolation, denied mutations and direct profile edits for both synthetic runners. The staging worker processed the synthetic ingestion request twice without duplicating the activity details. Direct group and management behavior was exercised with simulated claims. See [staging setup](release-2-staging-setup.md) for scope and results. |
| Backup and rollback | Verified the protected local archive and role export by restoring them in isolation. The Release 2 transaction and paired metadata rollback passed against that restore. |
| Items to close before rollout | The project operator accepted the owner-only, no-write OAuth scope. Confirm the proposed window and assign the release and Auth operators. Rehearse containment before scheduling. Refresh the inventory and recoverable backup immediately before the change, verify the refreshed restore, and obtain explicit production approval. Full tracker UI group workflow and a fresh interactive ChatGPT sign-in were not rerun in this review. |

## Proposed maintenance window and token containment

**Status: draft.** The project operator accepted owner-only reads and no writes for OAuth clients. The window starts only after explicit production approval, a confirmed date and time with timezone, and named release and Auth operators. The release operator owns the SQL, smoke checks and stop decisions. The Auth operator owns issuance controls, grant revocation and token verification. Identify who can run a live read from each connector and who can approve rollback.

| Phase | Proposed allowance | Work |
| --- | --- | --- |
| Before the window | Allow time for the full backup and isolated restore | Refresh and compare the production inventory, verify the backup restore, record Auth and MCP settings and verify both connector baselines. Recheck active OAuth clients and allowed callbacks. Freeze schema and privilege changes. Record the maximum remaining OAuth access token lifetime, including tokens minted before any recent expiry setting change, and rehearse the issuance pause and negative checks in staging. Confirm the plan still fits the available window. |
| Approved rollout | 15 minutes | Record the start, run the paired rollout once with error-stop enabled and verify the private snapshot, 48 policies, 10 guarded functions, no self-deletion RPC and expected grants. If the SQL transaction aborts, verify the baseline and stop. If the result is ambiguous, establish whether it committed before any retry. |
| Smoke checks and observation | 45 minutes | Check ChatGPT and Claude owner reads, OAuth write denial, direct tracker login and edits, and worker health. Watch Auth errors, RLS denials and the sync queue. Stop on unexpected data visibility, accepted OAuth writes, or tracker or worker regressions. |
| Rollback reserve | Verified maximum remaining token lifetime plus 30 minutes for rollback and smoke checks | If rollback is needed, start containment immediately. Keep Release 2 protections active until previously issued tokens are ineffective and rollback is approved. Extend containment if it takes longer than planned. |

### Token lifetime and staging rehearsal status

- On 31 December 2026, Supabase Authentication → Sessions showed an access token expiry of **3,600 seconds (60 minutes)** for both [staging](https://supabase.com/dashboard/project/smopmjkpjnrymkskpflz/auth/sessions) and [production](https://supabase.com/dashboard/project/xgxqlqukoghudciuyfaz/auth/sessions). These are configured lifetimes. The rehearsal has yet to measure the lifetime of a freshly issued OAuth JWT or observe its rejection after expiry. Recheck production settings and account for any older tokens with a longer lifetime before starting the countdown.
- **Staging grant and issuance checks passed.** A disposable runner and separate manually registered public client authenticated with PKCE. The exchange returned `expires_in = 3600`, matching the issued JWT's `exp - iat`. MCP, REST and RPC passed before revocation.
- Revoking the user grant returned HTTP 204 and the refresh attempt returned HTTP 400. The already issued access token then produced a tool error over MCP but still succeeded against REST and RPC with HTTP 200. Disabling the disposable registration caused fresh authorization, exchange of a code issued before the disable, and refresh to return HTTP 400. Existing staging connector grants were preserved.
- **Post-expiry replay pending.** The disposable bearer expires at 12:03:04 UTC on 31 December 2026. The replay is scheduled after a 90-second margin. Keep rollback blocked until all three surfaces reject it.

### Token containment before rollback

1. Inventory all affected clients and grants. Pause authorization and token issuance for those clients through the rehearsed Auth control. Verify a new authorization or code exchange cannot issue a token, and verify a previously valid refresh token cannot obtain a new one. If the control is project-wide, include that OAuth impact in the window approval. If either issuance path still works, stop and resolve it before starting the expiry countdown.
2. Revoke the affected user grants through Supabase Auth and confirm the inventory reflects the revocations. Keep previously working test access tokens securely available for verification. Record only timestamps, client IDs and outcomes. Revocation invalidates sessions and refresh tokens, but plan for issued bearer tokens to remain usable through their expiry. See [Supabase OAuth grant revocation](https://supabase.com/docs/reference/javascript/oauth-server-revokegrant) and [access token expiry after sign-out](https://supabase.com/docs/guides/auth/signout).
3. Wait out the verified maximum remaining lifetime from the time the last issuance path was confirmed closed, with a clock-skew margin. Before rollback, replay a previously working token for each client against MCP and direct REST and RPC. Confirm it is rejected and returns no data. Test GraphQL too if enabled. An MCP outage alone does not establish Data API containment. If token lifetime is unknown or any old token still works, keep the restrictions in place and stop.
4. With rollback approval, verify the same-database snapshot and execute the paired rollback. Confirm restored metadata and direct tracker and worker health. Keep OAuth issuance paused after rollback until the project operator explicitly approves reopening with the restored policies. When reopening is approved, restore the saved settings, have both clients authorize again, and repeat the owner-read checks for the intended policy state.

## Approved rollout only

Use a dedicated postgres session that stops on errors. Run docs/release-2-production-rollout.sql in full, once. It includes the four original security components. Do not concatenate older drafts or apply them again. A failed transaction must be rolled back before retry. A connection loss requires checking the actual commit state before proceeding.

Confirm exactly two private snapshot rows, 48 new restrictive policies, 10 guarded functions on the reviewed production baseline (11 when the reviewed self-deletion RPC already exists), unchanged worker permissions and zero excess grants on the target tables and defaults. Repeat the functional checks above with controlled identities and verify queued sync completion. Monitor authentication errors, ownership failures and failed writes. Stop on cross-runner visibility, permitted OAuth writes, broken tracker edits or worker regressions.

## Approved rollback only

1. Contain affected OAuth traffic before undoing protections. Stop issuance, revoke affected sessions and grants, and block or wait out existing access tokens across REST, RPC, GraphQL and MCP. Verify a previously issued token cannot reach the data. Disabling registration or disconnecting one connector alone is insufficient. Rollback can reopen writes, account deletion and group visibility.
2. Confirm the paired snapshot belongs to this target and matches its independently saved export. Verify ownership and restrict write access to the snapshot. The rollback executes stored function definitions. Never load a snapshot supplied by another project. Pause concurrent migrations, review the incident and obtain rollback authorization.
3. Run docs/release-2-production-rollback.sql in full with error-stop enabled. On a missing snapshot, unexpected grant, changed policy, timeout or mismatched definition, stop and roll back the failed transaction. Keep containment in place. Compare against the independent backup and prepare a separately reviewed repair. Never bypass the comparison or run just the policy drops.
4. Compare the new read-only inventory with the saved baseline. Check tracker functions, worker queue, review state and account isolation. Keep OAuth contained until protections are restored and tested. Retain the audit export after the on-database snapshot is removed.

## Outside the database transaction

The SQL does not change the OAuth server, public signup, dynamic registration, Site URL, consent path, client registrations, connectors, Vercel aliases, worker credentials or stored activity data. Staging-only changes are not production prerequisites. Do not copy staging settings, users or secrets into production. If a separate configuration change needs reversal, use its own saved settings and approval. Disconnect only the affected app, revoke its grants, restore the previous client and deployment configuration, and verify the issuer and redirects before resuming traffic. Do not reopen signup where first signup can acquire admin access. Rotate any temporary worker credential back out and verify the approved login state.

## Staging verification

### Live staging OAuth and MCP checks

| Client | Sign-in and MCP result |
| --- | --- |
| ChatGPT | Interactive OAuth consent previously passed for Test Runner 1 through the manually registered staging client. A new live latest-run read succeeded through Garmin MCP Staging with the existing OAuth grant under Release 2. This check did not repeat interactive sign-in or exercise production-style dynamic registration. |
| Claude | The project operator confirmed the separate staging connector worked after the staging OAuth and latest-run test was handed back. This result was reported by the operator. |

Both staging connectors now have a successful result under Release 2. Keep the production connector pointed at its current endpoint. Production rollout remains on hold pending the remaining preflight checks and explicit approval.


Run tests/sql/staging-release-2-rollback.sql only on running-tracker-staging, as one complete request. It reconstructs an earlier baseline from tracker migrations with synthetic grant differences, compares the rollout against the hardened live catalog, checks policy drift rejection, restores the baseline, then rolls the entire exercise back. The real staging database predates the paired snapshot, so do not run the standalone production rollback there. See release-2-staging-setup.md for observed results.
