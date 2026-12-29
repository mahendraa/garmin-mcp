-- DRAFT ONLY. Blocks writes by ALL OAuth clients to reviewed tracker tables.
-- Existing ownership policies continue to apply to direct sessions.
-- Review other OAuth integrations and privileged RPCs before applying.
begin;

create policy "direct_session_insert_activities" on public.activities as restrictive
  for insert to authenticated with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_update_activities" on public.activities as restrictive
  for update to authenticated using ((select auth.jwt()) ->> 'client_id' is null) with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_delete_activities" on public.activities as restrictive
  for delete to authenticated using ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_insert_activity_splits" on public.activity_splits as restrictive
  for insert to authenticated with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_update_activity_splits" on public.activity_splits as restrictive
  for update to authenticated using ((select auth.jwt()) ->> 'client_id' is null) with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_delete_activity_splits" on public.activity_splits as restrictive
  for delete to authenticated using ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_insert_activity_details" on public.activity_details as restrictive
  for insert to authenticated with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_update_activity_details" on public.activity_details as restrictive
  for update to authenticated using ((select auth.jwt()) ->> 'client_id' is null) with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_delete_activity_details" on public.activity_details as restrictive
  for delete to authenticated using ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_insert_garmin_connections" on public.garmin_connections as restrictive
  for insert to authenticated with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_update_garmin_connections" on public.garmin_connections as restrictive
  for update to authenticated using ((select auth.jwt()) ->> 'client_id' is null) with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_delete_garmin_connections" on public.garmin_connections as restrictive
  for delete to authenticated using ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_insert_sync_requests" on public.sync_requests as restrictive
  for insert to authenticated with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_update_sync_requests" on public.sync_requests as restrictive
  for update to authenticated using ((select auth.jwt()) ->> 'client_id' is null) with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_delete_sync_requests" on public.sync_requests as restrictive
  for delete to authenticated using ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_insert_runners" on public.runners as restrictive
  for insert to authenticated with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_update_runners" on public.runners as restrictive
  for update to authenticated using ((select auth.jwt()) ->> 'client_id' is null) with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_delete_runners" on public.runners as restrictive
  for delete to authenticated using ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_insert_profiles" on public.profiles as restrictive
  for insert to authenticated with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_update_profiles" on public.profiles as restrictive
  for update to authenticated using ((select auth.jwt()) ->> 'client_id' is null) with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_delete_profiles" on public.profiles as restrictive
  for delete to authenticated using ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_insert_groups" on public.groups as restrictive
  for insert to authenticated with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_update_groups" on public.groups as restrictive
  for update to authenticated using ((select auth.jwt()) ->> 'client_id' is null) with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_delete_groups" on public.groups as restrictive
  for delete to authenticated using ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_insert_daily_mileage" on public.daily_mileage as restrictive
  for insert to authenticated with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_update_daily_mileage" on public.daily_mileage as restrictive
  for update to authenticated using ((select auth.jwt()) ->> 'client_id' is null) with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_delete_daily_mileage" on public.daily_mileage as restrictive
  for delete to authenticated using ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_insert_weekly_mileage" on public.weekly_mileage as restrictive
  for insert to authenticated with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_update_weekly_mileage" on public.weekly_mileage as restrictive
  for update to authenticated using ((select auth.jwt()) ->> 'client_id' is null) with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_delete_weekly_mileage" on public.weekly_mileage as restrictive
  for delete to authenticated using ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_insert_time_trials" on public.time_trials as restrictive
  for insert to authenticated with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_update_time_trials" on public.time_trials as restrictive
  for update to authenticated using ((select auth.jwt()) ->> 'client_id' is null) with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_delete_time_trials" on public.time_trials as restrictive
  for delete to authenticated using ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_insert_workouts" on public.workouts as restrictive
  for insert to authenticated with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_update_workouts" on public.workouts as restrictive
  for update to authenticated using ((select auth.jwt()) ->> 'client_id' is null) with check ((select auth.jwt()) ->> 'client_id' is null);

create policy "direct_session_delete_workouts" on public.workouts as restrictive
  for delete to authenticated using ((select auth.jwt()) ->> 'client_id' is null);

commit;
