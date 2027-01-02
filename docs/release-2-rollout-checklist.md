# Release 2 readiness and rollback

**Release 2 is complete in production.** The approved transaction committed on 2 January 2027. The production smoke tests, ingestion test and final health check passed.

## Final production summary — 2 January 2027

- **Garmin MCP.** Exact run lookup by `activity_id` is live on Vercel from commit `0f6a94d`. ChatGPT and Claude each selected the correct runs by UUID when two runs shared a watch-local date. Release 2 enforces owner-only OAuth reads and denies OAuth writes.
- **Running Tracker.** The existing web app and on-demand Garmin sync are live. The standalone Garmin Personal API validation tooling passed live API and synthetic FIT checks and was published to GitHub as `fac0e6c`.
- **Garmin Worker.** The recovery and health-monitoring update in `fe5647e` is live in the scheduled Cloud Run job and the continuous Docker worker. Both completed production syncs without duplicates, and all 34 requests in the queue were complete at the post-deployment check.

**Deferred.** Running Tracker mobile development, restoring self-service account deletion in production, and publishing the user guide.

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

## Final preflight refresh — 31 December 2026

- The refreshed read-only production inventory matched the rehearsed baseline. The ChatGPT public and Claude confidential registrations and their callbacks matched the prior review, each with one non-revoked consent. GraphQL remained disabled.
- A fresh production database archive and separate role export restored into a network-isolated local Supabase PostgreSQL 17 instance. Checksums verified and the normalized catalog matched the live inventory. The restored counts were 12 tracker tables, 56 public RLS policies, 1,004 activities, 56 Auth users, two OAuth registrations and the worker role. Keep both archives together in private storage. Storage file contents are outside the database export.
- A direct coach sign-in to a loopback Running Tracker instance connected only to staging. The coach published a synthetic workout in one test group, switched to a second group where it was absent, and switched back to verify persistence. The workout and temporary groups were removed and the fixture role was restored.
- All seven ChatGPT Garmin MCP Staging tools returned successfully under the existing OAuth grant during the 31 December refresh. In the follow-up, the project operator confirmed disconnecting and reconnecting as Test Runner 1 and completing fresh interactive sign-in and consent. ChatGPT then showed Garmin MCP Staging connected, and a [live staging tool read](https://chatgpt.com/c/6b375cb5-7c38-83e8-b7f2-ffc603e256b8) returned the latest synthetic run via `get_latest_run` (29 December 2026, 5.23 km).
- Rehearsed Supabase dashboard client removal with separate staging public and confidential clients. Both passed PKCE sign-in and MCP/REST/RPC reads, and the confidential client used client_secret_post. Both issued 3,600-second access tokens. Grant revocation returned 204, refresh returned 400, and the already issued token still read through REST and RPC. After deleting each disposable registration through the staging dashboard, authorization, a previously issued code exchange and refresh all returned 400. The actual production registrations were inspected only.
- Both post-expiry staging replays passed on 31 December 2026. The confidential client replay at 14:26:58 UTC returned HTTP 401 on MCP, REST and RPC. The public client replay at 14:53:09 UTC returned HTTP 401 on all three endpoints. If using the dashboard deletion plan in production, approve the client re-registration and re-consent impact in the maintenance window.

## Production preflight — 2 January 2027

- The certificate-verified, read-only production inventory matched the reviewed baseline. The two active OAuth registrations and their callbacks matched the approved inventory. ChatGPT was dynamic public and Claude was dynamic confidential with `client_secret_post`. Each had one unrevoked consent. GraphQL remained disabled.
- Both production connectors completed a live latest-run read and returned 10.01 km. The Claude read was verified in the [production smoke-test chat](https://claude.ai/chat/e910bd1d-b630-3aaa-9cc6-69eb12125ca3).
- The fresh database archive and separate role export passed SHA-256 verification and restored into a network-isolated PostgreSQL 17 container. The restored catalog matched the live catalog after normalizing the PostgreSQL minor version and default-grant ordering. The restore contained 12 tracker tables, 56 public RLS policies, 1,011 activities, 56 Auth users, two OAuth registrations and the worker role. The archives and verification outputs are in the private backup directory `preflight-20270102T052000Z.JIAhdB`. Storage object contents are outside the database export.

## Proposed maintenance window and token containment

**Approved on 2 January 2027.** The project operator authorized an immediate start after prechecks and confirmed the schema and privilege change freeze and token expiry history.

**Original proposed window** — Saturday, 2 January 2027, **15:00–18:00 IST (09:30–12:30 UTC)**. Begin pre-window checks at 14:30 IST. Allow 15 minutes for rollout, 45 minutes for smoke checks, and 95 minutes for the token expiry wait and rollback. The 95-minute estimate assumes a verified 60-minute maximum remaining token lifetime, a five-minute clock-skew margin and 30 minutes for rollback and smoke checks. The window leaves 25 additional minutes for containment setup or delays. Extend or reschedule if the verified lifetime or the remaining work exceeds the window.

| Role | Proposed operator and responsibility |
| --- | --- |
| Release operator | Codex runs the approved SQL, verifies the catalog, coordinates smoke checks and calls a stop when a check fails. |
| Auth operator | Mahendra Athneria owns production Auth dashboard changes, grant revocation and containment decisions. Codex assists with verification. |
| Connector smoke checks | Codex runs the ChatGPT and Claude production reads. Mahendra handles interactive sign-in or consent if required. |
| Rollout and rollback approver | Mahendra Athneria gives explicit approval for rollout, any rollback and reopening OAuth after rollback. |

**Proposed OAuth containment** — Keep both registrations active for the rollout and smoke checks. If rollback is needed and the client-removal impact has been explicitly approved, use the staging-rehearsed dashboard removal procedure for the affected production registrations. Record the current registration settings, secure a previously working bearer for each client, revoke the grants, and remove the registrations. Confirm that fresh authorization, exchange of a previously issued code, and refresh cannot issue tokens. Start the expiry wait only after those checks pass. After the verified maximum remaining lifetime plus five minutes, replay each prior bearer against MCP, REST and RPC and require HTTP 401 across all three. Keep Release 2 protections active until containment is verified and rollback is approved. Dashboard removal requires re-registration and fresh user consent. Reopen OAuth only after separate approval.

| Phase | Proposed allowance | Work |
| --- | --- | --- |
| Before the window | Allow time for the full backup and isolated restore | Refresh and compare the production inventory, verify the backup restore, record Auth and MCP settings and verify both connector baselines. Recheck active OAuth clients and allowed callbacks. Freeze schema and privilege changes. Record the maximum remaining OAuth access token lifetime, including tokens minted before any recent expiry setting change, and rehearse the issuance pause and negative checks in staging. Confirm the plan still fits the available window. |
| Approved rollout | 15 minutes | Record the start, run the paired rollout once with error-stop enabled and verify the private snapshot, 48 policies, 10 guarded functions, no self-deletion RPC and expected grants. If the SQL transaction aborts, verify the baseline and stop. If the result is ambiguous, establish whether it committed before any retry. |
| Smoke checks and observation | 45 minutes | Check ChatGPT and Claude owner reads, OAuth write denial, direct tracker login and edits, and worker health. Watch Auth errors, RLS denials and the sync queue. Stop on unexpected data visibility, accepted OAuth writes, or tracker or worker regressions. |
| Rollback reserve | Verified maximum remaining token lifetime plus a five-minute clock-skew margin and 30 minutes for rollback and smoke checks | If rollback is needed, start containment immediately. Keep Release 2 protections active until previously issued tokens are ineffective and rollback is approved. Extend containment if it takes longer than planned. |

### Token lifetime and staging rehearsal status

- On 31 December 2026, Supabase Authentication → Sessions showed an access token expiry of **3,600 seconds (60 minutes)** for both [staging](https://supabase.com/dashboard/project/smopmjkpjnrymkskpflz/auth/sessions) and [production](https://supabase.com/dashboard/project/xgxqlqukoghudciuyfaz/auth/sessions). These are configured lifetimes. Staging measurements and replay results are recorded below and in the final preflight refresh. Recheck production settings and account for any older tokens with a longer lifetime before starting the countdown.
- **Staging grant and issuance checks passed.** A disposable runner and separate manually registered public client authenticated with PKCE. The exchange returned `expires_in = 3600`, matching the issued JWT's `exp - iat`. MCP, REST and RPC passed before revocation.
- Revoking the user grant returned HTTP 204 and the refresh attempt returned HTTP 400. The already issued access token then produced a tool error over MCP but still succeeded against REST and RPC with HTTP 200. Disabling the disposable registration caused fresh authorization, exchange of a code issued before the disable, and refresh to return HTTP 400. Existing staging connector grants were preserved.
- **Post-expiry replay passed.** At 2026-12-31T12:05:00.152Z, the expired disposable bearer was denied by MCP (HTTP 401), REST (HTTP 401) and RPC (HTTP 401). The rehearsal used a disposable public client; validate the supported production Auth control and both production client flows during the approved window.

### Token containment before rollback

1. Inventory all affected clients and grants. Pause authorization and token issuance for those clients through the rehearsed Auth control. Verify a new authorization or code exchange cannot issue a token, and verify a previously valid refresh token cannot obtain a new one. If the control is project-wide, include that OAuth impact in the window approval. If either issuance path still works, stop and resolve it before starting the expiry countdown.
2. Revoke the affected user grants through Supabase Auth and confirm the inventory reflects the revocations. Keep previously working test access tokens securely available for verification. Record only timestamps, client IDs and outcomes. Revocation invalidates sessions and refresh tokens, but plan for issued bearer tokens to remain usable through their expiry. See [Supabase OAuth grant revocation](https://supabase.com/docs/reference/javascript/oauth-server-revokegrant) and [access token expiry after sign-out](https://supabase.com/docs/guides/auth/signout).
3. Wait out the verified maximum remaining lifetime from the time the last issuance path was confirmed closed, with a clock-skew margin. Before rollback, replay a previously working token for each client against MCP and direct REST and RPC. Confirm it is rejected and returns no data. Test GraphQL too if enabled. An MCP outage alone does not establish Data API containment. If token lifetime is unknown or any old token still works, keep the restrictions in place and stop.
4. With rollback approval, verify the same-database snapshot and execute the paired rollback. Confirm restored metadata and direct tracker and worker health. Keep OAuth issuance paused after rollback until the project operator explicitly approves reopening with the restored policies. When reopening is approved, restore the saved settings, have both clients authorize again, and repeat the owner-read checks for the intended policy state.

## Approved rollout only

Use a dedicated postgres session that stops on errors. Run docs/release-2-production-rollout.sql in full, once. It includes the four original security components. Do not concatenate older drafts or apply them again. A failed transaction must be rolled back before retry. A connection loss requires checking the actual commit state before proceeding.

Confirm exactly two private snapshot rows, 48 new restrictive policies, 10 guarded functions on the reviewed production baseline (11 when the reviewed self-deletion RPC already exists), unchanged worker permissions and zero excess grants on the target tables and defaults. Repeat the functional checks above with controlled identities and verify queued sync completion. Monitor authentication errors, ownership failures and failed writes. Stop on cross-runner visibility, permitted OAuth writes, broken tracker edits or worker regressions.

### Production rollout and smoke checks — 2 January 2027

- The production catalog matched the reviewed baseline immediately before rollout. The operator confirmed the change freeze and that no longer-lived OAuth tokens remained valid. The rollout started at 05:37:26 UTC and committed successfully.
- Verified two private snapshot rows, 48 restrictive policies, 10 guarded functions, no account deletion RPC and no excess table or default grants. Explicit worker grants and policies matched the before snapshot.
- ChatGPT and [Claude](https://claude.ai/chat/1eed36c2-70e4-3a44-914f-5b5df954e16c) each completed a live production latest-run read and returned 10.01 km for 28 December 2026.
- Transaction-rolled-back probes for both client identities verified owner-only reads, peer isolation, hidden groups and workouts, and denied OAuth profile writes. Direct-session no-op profile updates succeeded in those probes. The tracker UI loaded under an existing direct session.
- The worker role and its access checks passed. All 32 prior sync requests were complete.
- A follow-up used the production tracker's **Garmin sync → Sync now** action once for the connected operator's runner. The worker completed request `4b6fb9b6-5b15-4d41-877a-bd61f4dd6086` at 05:43:09 UTC on 2 January with status `done` and no error. The runner's last-sync timestamp advanced. The same 144 Garmin activities, 144 detail rows and 195 split rows were present before and after. Each Garmin activity ID, detail key and split key was unique. Garmin returned no new runs to review, so this check covered a fresh sync of existing data.

### Final production health check — 2 January 2027

- Reviewed Supabase logs from the rollout start at 05:37:26 UTC through the final check. The scoped query covered 10 Auth, 52 Auth and REST gateway, 63 Postgres and nine PostgREST events. It found no error-level events, Auth or REST HTTP 4xx or 5xx responses, or RLS or permission-denial entries in those sources.
- All 33 production sync requests were complete. The queue contained no pending, running or failed requests. The fresh production ingestion request had completed without duplicates.

### Freeze lifted and rollback materials retained — 2 January 2027

- The project operator lifted the production schema and privilege change freeze after the final health check. Normal production changes may resume. Reinstate the freeze before any approved rollback. Later schema or grant changes can cause the paired rollback to reject catalog drift.
- Keep both rows in the private production `garmin_r2_backup.snapshot` intact and outside exposed schemas while rollback remains an option. The independent same-database export, production database archive, role export, checksums, inventory, settings and rollout log are stored together in private backup directory `preflight-20270102T052000Z.JIAhdB`. Both checksum manifests were verified. Retain the paired rollback SQL with the release record.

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
| ChatGPT | The project operator confirmed fresh interactive OAuth sign-in and consent as Test Runner 1 through the manually registered staging client. A subsequent live ChatGPT latest-run read succeeded under Release 2. Production-style dynamic registration was outside the scope of this staging check. |
| Claude | The project operator confirmed the separate staging connector worked after the staging OAuth and latest-run test was handed back. This result was reported by the operator. |

Both staging connectors recorded successful results before the approved production rollout. See the production smoke-test results above.


Run tests/sql/staging-release-2-rollback.sql only on running-tracker-staging, as one complete request. It reconstructs an earlier baseline from tracker migrations with synthetic grant differences, compares the rollout against the hardened live catalog, checks policy drift rejection, restores the baseline, then rolls the entire exercise back. The real staging database predates the paired snapshot, so do not run the standalone production rollback there. See release-2-staging-setup.md for observed results.
