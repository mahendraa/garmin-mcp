-- REVIEW ONLY. Paired transaction. See release-2-rollout-checklist.md before use.
-- Take an independent backup. Never reuse another project snapshot.
begin;
-- Include inside a transaction as postgres. Snapshot only metadata, never runner data.
set local search_path = pg_catalog, public;
set local lock_timeout = '3s';
set local statement_timeout = '30s';
create temporary view r2_state as
with rel as (
  select c.* from pg_class c where relnamespace='public'::regnamespace and relkind in ('r','p')
), fn as (
  select p.* from pg_proc p where pronamespace='public'::regnamespace and proname in
   ('admin_assign_member','admin_delete_member','set_runner_access','admin_member_emails',
    'list_runner_access','delete_my_account','can_access_runner','can_manage_runner',
    'can_manage_group','runner_account_active','my_accessible_groups')
), grants as (
  select 'table' kind,relname::text obj,x.* from rel
    cross join lateral aclexplode(coalesce(relacl,acldefault('r',relowner))) x
  union all
  select 'function',oid::regprocedure::text,x.* from fn
    cross join lateral aclexplode(coalesce(proacl,acldefault('f',proowner))) x
  union all
  select 'default','postgres',x.* from pg_default_acl
    cross join lateral aclexplode(defaclacl) x
    where defaclnamespace='public'::regnamespace and defaclrole=(select oid from pg_roles where rolname='postgres') and defaclobjtype='r'
)
select jsonb_build_object(
  'tables',(select jsonb_object_agg(relname,jsonb_build_array(oid,relowner,relrowsecurity,relforcerowsecurity)) from rel),
  'columns',(select jsonb_object_agg(attrelid||':'||attnum,attacl) from pg_attribute
    where attrelid in (select oid from rel) and attacl is not null and not attisdropped),
  'policies',(select jsonb_object_agg(tablename||':'||policyname,to_jsonb(p)) from pg_policies p where schemaname='public'),
  'functions',(select jsonb_object_agg(oid::regprocedure::text,jsonb_build_object(
     'oid',oid,'owner',proowner,'ddl',pg_get_functiondef(oid),'body',md5(prosrc))) from fn),
  'acl',(select jsonb_agg(to_jsonb(g) order by kind,obj,grantor,grantee,privilege_type,is_grantable) from grants g),
  'global_defaults',(select defaclacl::text from pg_default_acl where defaclrole=(select oid from pg_roles where rolname='postgres')
    and defaclobjtype='r' and defaclnamespace=0)
) as state;
-- One fresh, private, persistent snapshot per release. Never overwrite a previous one.
create schema garmin_r2_backup authorization postgres;
revoke all on schema garmin_r2_backup from public, anon, authenticated, service_role, garmin_sync;
create table garmin_r2_backup.snapshot (
  phase text primary key check (phase in ('before','after')), state jsonb not null
);
revoke all on garmin_r2_backup.snapshot from public, anon, authenticated, service_role, garmin_sync;
alter table garmin_r2_backup.snapshot enable row level security;
do $pre$
declare s jsonb; item record;
begin
 if current_user <> 'postgres' or current_setting('server_version_num')::int < 170000 then
   raise exception 'Reviewed PostgreSQL 17+ postgres session required'; end if;
 select state into strict s from pg_temp.r2_state;
 if (select count(*) from jsonb_object_keys(s->'tables')) <> 12
    or (select count(*) from jsonb_object_keys(s->'functions')) <> (10 +
      case when to_regprocedure('public.delete_my_account()') is null then 0 else 1 end)
    or exists (select from pg_policies where schemaname='public' and
      (policyname like 'direct_session_%' or policyname='oauth_owner_read'))
    or exists (select from pg_class where relnamespace='public'::regnamespace and relkind in ('r','p')
      and (not relrowsecurity or relowner<>'postgres'::regrole))
    or exists (select from pg_attribute a cross join lateral aclexplode(a.attacl) x
       where attrelid in (select oid from pg_class where relnamespace='public'::regnamespace)
       and x.grantee in ('authenticated'::regrole,'anon'::regrole) and x.privilege_type='REFERENCES')
 then raise exception 'Unexpected table, policy, column grant or function inventory'; end if;
 for item in select * from (values
  ('public.admin_assign_member(uuid,uuid,text)','6a1a421a0f8da19fcffd992933faefe5'),
  ('public.admin_delete_member(uuid,text)','c81547969dbf00488c18c5e390281bed'),
  ('public.admin_member_emails()','3812f6fdd05161d7ddc7433d2166daca'),
  ('public.list_runner_access()','b678e4d1bf4a74077f5db3c437377bce'),
  ('public.set_runner_access(uuid,text)','cd16a3854585679b62a6bdd206d972eb')
 ) v(sig,digest) loop
   if not exists(select from pg_proc where oid=item.sig::regprocedure and prosecdef
        and proowner='postgres'::regrole and md5(prosrc)=item.digest)
   then raise exception 'Unreviewed original RPC %',item.sig; end if;
 end loop;
 if exists (select from jsonb_array_elements(s->'acl') a
    where (a->>'grantee')::oid in (0,'anon'::regrole,'authenticated'::regrole)
      and (a->>'kind'='function' or a->>'privilege_type' in ('REFERENCES','TRIGGER','TRUNCATE','MAINTAIN'))
      and ((a->>'grantor')::oid <> 'postgres'::regrole or (a->>'is_grantable')::boolean))
 then raise exception 'Nonstandard grantor or grant option needs separate review'; end if;
 insert into garmin_r2_backup.snapshot values ('before',s);
end $pre$;
-- DRAFT ONLY. Blocks writes by ALL OAuth clients to reviewed tracker tables.
-- Existing ownership policies continue to apply to direct sessions.
-- Review other OAuth integrations and privileged RPCs before applying.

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

-- DRAFT ONLY. Generated from read-only live function definitions.
-- Compare definitions and grants with the target database before applying.

CREATE OR REPLACE FUNCTION public.admin_assign_member(p_user_id uuid, p_group_id uuid, p_role text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_old_role text;
  v_existing_coach uuid;
begin
  if (auth.jwt() ->> 'client_id') is not null then
    raise exception 'OAuth clients cannot use this function' using errcode = '42501';
  end if;
  if not public.is_admin() then raise exception 'Only admins can manage group membership'; end if;
  if p_role not in ('runner', 'coach') then raise exception 'Role must be runner or coach'; end if;
  if not exists (select 1 from public.groups where id = p_group_id and is_active) then raise exception 'Choose an active group'; end if;
  select role into v_old_role from public.profiles where id = p_user_id for update;
  if not found then raise exception 'Member not found'; end if;
  if v_old_role = 'admin' then raise exception 'Admin accounts cannot be reassigned as runners or coaches'; end if;

  if p_role = 'coach' then
    select coach_user_id into v_existing_coach from public.groups where id = p_group_id for update;
    if v_existing_coach is not null and v_existing_coach <> p_user_id then
      update public.groups set coach_user_id = null where id = p_group_id;
      if not exists (select 1 from public.groups where coach_user_id = v_existing_coach) then
        update public.profiles set role = 'runner' where id = v_existing_coach and role = 'coach';
      end if;
    end if;
    update public.groups set coach_user_id = p_user_id where id = p_group_id;
    update public.profiles set role = 'coach' where id = p_user_id;
  else
    update public.groups set coach_user_id = null where coach_user_id = p_user_id;
    update public.profiles set group_id = p_group_id, role = 'runner' where id = p_user_id;
    update public.runners set group_id = p_group_id where user_id = p_user_id;
  end if;
end;
$function$;
revoke all on function public.admin_assign_member(uuid,uuid,text) from public, anon;
grant execute on function public.admin_assign_member(uuid,uuid,text) to authenticated;

CREATE OR REPLACE FUNCTION public.admin_delete_member(p_user_id uuid, p_expected_email text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  actual_email text;
  target_role text;
begin
  if (auth.jwt() ->> 'client_id') is not null then
    raise exception 'OAuth clients cannot use this function' using errcode = '42501';
  end if;
  if not public.is_admin() then raise exception 'Only an Admin can permanently delete an account'; end if;
  select p.role, u.email into target_role, actual_email
  from public.profiles p join auth.users u on u.id = p.id
  where p.id = p_user_id for update of p;
  if not found then raise exception 'Account not found'; end if;
  if target_role = 'admin' then raise exception 'Admin accounts cannot be deleted here'; end if;
  if lower(btrim(coalesce(p_expected_email, ''))) <> lower(coalesce(actual_email, '')) then
    raise exception 'The email does not match this account';
  end if;
  delete from public.runners where user_id = p_user_id;
  delete from auth.users where id = p_user_id;
end;
$function$;
revoke all on function public.admin_delete_member(uuid,text) from public, anon;
grant execute on function public.admin_delete_member(uuid,text) to authenticated;

CREATE OR REPLACE FUNCTION public.admin_member_emails()
 RETURNS TABLE(user_id uuid, email text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p.id, u.email::text from public.profiles p
  join auth.users u on u.id = p.id
  where (auth.jwt() ->> 'client_id') is null and  p.role <> 'admin' and public.is_admin()
  order by p.display_name, p.id;
$function$;
revoke all on function public.admin_member_emails() from public, anon;
grant execute on function public.admin_member_emails() to authenticated;

CREATE OR REPLACE FUNCTION public.list_runner_access()
 RETURNS TABLE(user_id uuid, display_name text, email text, email_verified boolean, group_id uuid, group_name text, access_status text, access_updated_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p.id, p.display_name, u.email::text, (u.email_confirmed_at is not null),
    p.group_id, g.name, p.access_status, p.access_updated_at
  from public.profiles p
  join auth.users u on u.id = p.id
  join public.groups g on g.id = p.group_id
  where (auth.jwt() ->> 'client_id') is null and  p.role = 'runner' and public.can_manage_group(p.group_id)
  order by p.display_name, p.id;
$function$;
revoke all on function public.list_runner_access() from public, anon;
grant execute on function public.list_runner_access() to authenticated;

CREATE OR REPLACE FUNCTION public.set_runner_access(p_user_id uuid, p_status text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  target public.profiles%rowtype;
  target_email_verified boolean;
begin
  if (auth.jwt() ->> 'client_id') is not null then
    raise exception 'OAuth clients cannot use this function' using errcode = '42501';
  end if;
  select * into target from public.profiles where id = p_user_id for update;
  if not found or target.role <> 'runner' or not public.can_manage_group(target.group_id) then
    raise exception 'You cannot manage this runner';
  end if;
  if p_status is null or p_status not in ('active', 'disabled', 'rejected') then
    raise exception 'Invalid access status';
  end if;
  if p_status = 'rejected' and target.access_status <> 'pending' then
    raise exception 'Only pending requests can be rejected';
  end if;
  if p_status = 'active' then
    select email_confirmed_at is not null into target_email_verified
      from auth.users where id = p_user_id;
    if not coalesce(target_email_verified, false) then
      raise exception 'Runner must verify their email before approval';
    end if;
  end if;
  update public.profiles set access_status = p_status, access_updated_at = now(),
    access_updated_by = auth.uid() where id = p_user_id;
end;
$function$;
revoke all on function public.set_runner_access(uuid,text) from public, anon;
grant execute on function public.set_runner_access(uuid,text) to authenticated;

-- Account guard. Preserve the reviewed 0006 body, owner, ACL and search path.
do $patch$
declare
  target regprocedure := to_regprocedure('public.delete_my_account()');
  original text;
begin
  -- A baseline without this RPC must stay without it.
  if target is null then
    return;
  end if;
  select pg_get_functiondef(oid) into strict original from pg_proc
  where oid = target and proowner = 'postgres'::regrole and prosecdef and prorettype = 'void'::regtype
    and md5(prosrc) = '11a5c4d5cf9deca08087b625a868c411'
    and not has_function_privilege('anon', oid, 'execute')
    and has_function_privilege('authenticated', oid, 'execute');
  execute replace(original, 'if current_user_id is null then', $guard$if (auth.jwt() ->> 'client_id') is not null then
    raise exception 'OAuth clients cannot use this function' using errcode = '42501';
  end if;
  if current_user_id is null then$guard$);
  if pg_get_functiondef(target) = original then
    raise exception 'Account guard was not installed';
  end if;
end;
$patch$;
-- Owner policies and helper guards. Requires PostgreSQL 17+.
-- Use the existing ownership mapping, never compare runner_id to auth.uid().
-- No OAuth group/workout access. Preserve the original direct-session helper bodies.

set local lock_timeout='3s';
do $migration$
declare
 t text; predicate text; f record; src text; guarded text;
begin
 foreach t in array array['profiles','runners','groups','workouts','daily_mileage','weekly_mileage','time_trials','activities','activity_splits','activity_details','garmin_connections','sync_requests'] loop
  predicate := case
   when t='profiles' then 'id = (select auth.uid())'
   when t='runners' then 'user_id = (select auth.uid())'
   when t in ('groups','workouts') then 'false'
   when t in ('activity_splits','activity_details') then 'exists (select 1 from public.activities a where a.id=activity_id and public.owns_runner(a.runner_id))'
   else 'public.owns_runner(runner_id)' end;
  execute format('create policy oauth_owner_read on public.%I as restrictive for select to authenticated using ((select auth.jwt() ->> ''client_id'') is null or (%s))',t,predicate);
  execute format('revoke truncate, trigger, references, maintain on public.%I from anon, authenticated',t);
  if has_table_privilege('anon',format('public.%I',t),'TRUNCATE,TRIGGER,REFERENCES,MAINTAIN') or has_table_privilege('authenticated',format('public.%I',t),'TRUNCATE,TRIGGER,REFERENCES,MAINTAIN') then raise exception 'Residual grant on %',t; end if;
 end loop;
 for f in select * from (values
 ('public.can_access_runner(uuid)','1ac6842f6ddd346d4d395c759e40f60d','public.is_active_member() and public.owns_runner(rid)'),
 ('public.can_manage_runner(uuid)','72674a40796df195318c043c7e30f233','false'),
 ('public.can_manage_group(uuid)','0eb95a43ca37d53f0282f976986d13a5','false'),
 ('public.runner_account_active(uuid)','7e3178d2792389e6c1fce588e98fa603','coalesce(uid=auth.uid(),false) and public.is_active_member()'),
 ('public.my_accessible_groups()','93c5ef3d8be0a170b82ff0d344b51dbc',null)
 ) x(sig,fingerprint,oauth_result) loop
  select prosrc into strict src from pg_proc where oid=f.sig::regprocedure and prosecdef and md5(prosrc)=f.fingerprint;
  guarded := case when f.oauth_result is null then replace(src,'where g.is_active','where (auth.jwt() ->> ''client_id'') is null and g.is_active')
   else format('select case when (auth.jwt() ->> ''client_id'') is not null then (%s) else (%s) end',f.oauth_result,rtrim(btrim(src,E' \n\r\t'),';')) end;
  execute replace(pg_get_functiondef(f.sig::regprocedure),src,guarded);
  if (select prosrc from pg_proc where oid=f.sig::regprocedure) is distinct from guarded or guarded=src then raise exception 'Helper drift %',f.sig; end if;
 end loop;
end $migration$;
alter default privileges for role postgres in schema public revoke truncate, trigger, references, maintain on tables from anon, authenticated;
do $seal$
declare s jsonb; baseline_functions jsonb;
begin
 select state->'functions' into strict baseline_functions from garmin_r2_backup.snapshot where phase='before';
 select state into strict s from pg_temp.r2_state;
 if (select count(*) from pg_policies where schemaname='public' and roles='{authenticated}'
   and permissive='RESTRICTIVE' and (policyname='oauth_owner_read' or policyname like 'direct_session_%'))<>48
   or array(select jsonb_object_keys(s->'functions') order by 1)
      is distinct from array(select jsonb_object_keys(baseline_functions) order by 1)
   or exists(select from jsonb_each(s->'functions') f where position('client_id' in f.value->>'ddl')=0)
   or exists(select from jsonb_array_elements(s->'acl') a where a->>'kind'='default'
      and (a->>'grantee')::oid in ('anon'::regrole,'authenticated'::regrole)
      and a->>'privilege_type' in ('TRUNCATE','TRIGGER','REFERENCES','MAINTAIN'))
 then raise exception 'Incomplete security rollout'; end if;
 insert into garmin_r2_backup.snapshot values ('after',s);
end $seal$;
drop view pg_temp.r2_state;
commit;
