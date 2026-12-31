-- Applied once on running-tracker-staging only. Requires PostgreSQL 17+.
-- Use the existing ownership mapping, never compare runner_id to auth.uid().
-- No OAuth group/workout access. Preserve the original direct-session helper bodies.
begin;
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
commit;
