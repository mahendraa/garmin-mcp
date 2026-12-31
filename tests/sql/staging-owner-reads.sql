-- Staging only. Execute as a complete script. All synthetic data rolls back.
-- Each owned table has exactly one fixture per runner, so own minus other must be 1.
begin;
set local lock_timeout='3s';
do $test$
declare
 u uuid:=gen_random_uuid(); v uuid:=gen_random_uuid(); r uuid; s uuid; a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); d date:='2026-01-02'; g uuid:=gen_random_uuid(); k text; t text; n int;
begin
 insert into public.groups(id,name) values(g,g::text);
 insert into auth.users(id,email,raw_user_meta_data) values(u,u||'@example.invalid',jsonb_build_object('group_id',g)),(v,v||'@example.invalid',jsonb_build_object('group_id',g));
 update public.profiles set role='runner',access_status='active' where id in (u,v);
 select id into strict r from public.runners where user_id=u and group_id=g;
 select id into strict s from public.runners where user_id=v and group_id=g;
 insert into public.activities(id,runner_id,garmin_activity_id,activity_type,start_time_local,distance_m,duration_s) values(a,r,1,'running',d,2000,600),(b,s,1,'running',d,3000,900);
 insert into public.activity_splits(activity_id,km_index,split_sec,source) values(a,1,300,'laps'),(b,1,300,'laps');
 insert into public.activity_details(activity_id,fit_data) values(a,'{}'),(b,'{}');
 insert into public.daily_mileage(runner_id,mileage_date,km) values(r,d,2),(s,d,3);
 insert into public.weekly_mileage(runner_id,week_start,km) values(r,d-4,2),(s,d-4,3);
 insert into public.time_trials(runner_id,trial_date,distance_km,splits_sec) select x,d,5,array[300,300,300,300,300] from unnest(array[r,s]) x;
 insert into public.garmin_connections(runner_id) values(r),(s);
 insert into public.sync_requests(runner_id,source) values(r,'app'),(s,'app');
 foreach k in array array['runner','coach','admin'] loop
  update public.profiles set role=k where id=u;
  update public.groups set coach_user_id=case when k='coach' then u end where id=g;
  set local role authenticated;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','client_id','staging-check')::text,true);
  if not exists(select from public.runners where id=r) or exists(select from public.runners where id<>r) or not exists(select from public.profiles where id=u) or exists(select from public.profiles where id<>u) or exists(select from public.groups) or exists(select from public.workouts) then raise exception 'identity visibility %',k; end if;
  if public.can_access_runner(s) or public.can_manage_runner(s) or public.can_manage_group(g) or public.runner_account_active(v) or exists(select from public.my_accessible_groups()) or not public.can_access_runner(r) then raise exception 'helper visibility %',k; end if;
  foreach t in array array['daily_mileage','weekly_mileage','time_trials','activities','garmin_connections','sync_requests','activity_splits','activity_details'] loop
   if t in ('activity_splits','activity_details') then
    execute format('select count(*) filter(where activity_id=$1)-count(*) filter(where activity_id<>$1) from public.%I',t) into n using a;
   else
    execute format('select count(*) filter(where runner_id=$1)-count(*) filter(where runner_id<>$1) from public.%I',t) into n using r;
   end if;
   if n<>1 then raise exception 'owner check % % %',k,t,n; end if;
  end loop;
  update public.activities set import_state='ignored' where id=a;
  if found then raise exception 'OAuth write'; end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated')::text,true);
  if not exists(select from public.runners where id=s) or not exists(select from public.profiles where id=v) or not exists(select from public.daily_mileage where runner_id=s) or not exists(select from public.my_accessible_groups() where id=g) then raise exception 'direct sharing %',k; end if;
  if k<>'runner' and (not public.can_manage_runner(s) or not exists(select from public.activities where id=b)) then raise exception 'direct manager %',k; end if;
  reset role;
 end loop;
 update public.profiles set role='runner' where id=u;
 set local role authenticated;
 perform public.review_garmin_activity(a,'imported');
 reset role;
 if not exists(select from public.activities where id=a and import_state='imported') then raise exception 'review failed'; end if;
end $test$;
rollback;
with worker as (
 select table_name||column_name||privilege_type as entry from information_schema.column_privileges where table_schema='public' and grantee='garmin_sync'
 union all select table_name||privilege_type from information_schema.table_privileges where table_schema='public' and grantee='garmin_sync'
 union all select tablename||cmd||coalesce(qual,'')||coalesce(with_check,'') from pg_policies where schemaname='public' and 'garmin_sync'=any(roles))
select 'worker' as item,md5(string_agg(entry,',' order by entry)) as result from worker
union all select 'excess role/table pairs',count(*)::text from pg_class c cross join (values ('anon'),('authenticated')) x(r) where c.relnamespace='public'::regnamespace and c.relkind='r' and has_table_privilege(r,c.oid,'TRUNCATE,TRIGGER,REFERENCES,MAINTAIN')
union all select 'owner policies',count(*)::text from pg_policies where schemaname='public' and policyname='oauth_owner_read' and permissive='RESTRICTIVE' and cmd='SELECT'
union all select 'postgres defaults',defaclacl::text from pg_default_acl where defaclnamespace='public'::regnamespace and defaclrole='postgres'::regrole and defaclobjtype='r'
union all select 'test users',count(*)::text from auth.users where email=id::text||'@example.invalid';
