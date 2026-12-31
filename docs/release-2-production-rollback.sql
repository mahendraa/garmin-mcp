-- REVIEW ONLY. Paired transaction. See release-2-rollout-checklist.md before use.
-- Suspend OAuth and contain live tokens first. This restores previous access.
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
-- Restore only the paired, same-database snapshot. No fallback to assumed grants.
do $restore$
declare
 prior jsonb; deployed jsonb; actual jsonb; obj record; a record;
 recipient text; target text; verb text;
begin
 if current_user <> 'postgres' or not exists (
    select from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='garmin_r2_backup' and n.nspowner='postgres'::regrole
      and c.relname='snapshot' and c.relkind='r' and c.relowner='postgres'::regrole and c.relrowsecurity)
 then raise exception 'Missing trusted Release 2 snapshot'; end if;
 select state into strict prior from garmin_r2_backup.snapshot where phase='before';
 select state into strict deployed from garmin_r2_backup.snapshot where phase='after';
 select state into strict actual from pg_temp.r2_state;
 if actual is distinct from deployed then
    raise exception 'Release 2 drift: refusing rollback';
 end if;
 for obj in select tablename,policyname from pg_policies where schemaname='public'
   and (policyname='oauth_owner_read' or policyname like 'direct_session_%') order by tablename,policyname
 loop
   execute format('drop policy %I on public.%I',obj.policyname,obj.tablename);
 end loop;
 for obj in select key,value from jsonb_each(prior->'functions') loop
   if (obj.value->>'oid')::oid <> obj.key::regprocedure::oid then raise exception 'Function replaced'; end if;
   execute obj.value->>'ddl';
 end loop;
 -- Reverse only changed ACL entries. Unrelated grants and existing grantors stay intact.
 for a in
  with old_acl as (select value from jsonb_array_elements(prior->'acl')),
       new_acl as (select value from jsonb_array_elements(deployed->'acl'))
  select coalesce(o.value,n.value) as entry, n.value is null as add_back
  from old_acl o full join new_acl n using(value)
  where o.value is null or n.value is null
 loop
   recipient := case (a.entry->>'grantee')::oid
     when 0 then 'public' when 'anon'::regrole then 'anon'
     when 'authenticated'::regrole then 'authenticated' end;
   verb := a.entry->>'privilege_type';
   if recipient is null or (a.entry->>'is_grantable')::boolean or
      (a.entry->>'grantor')::oid <> 'postgres'::regrole then raise exception 'Unexpected ACL delta'; end if;
   if a.entry->>'kind'='function' and verb='EXECUTE' then
     target := 'function ' || (a.entry->>'obj')::regprocedure::text;
   elsif verb in ('TRIGGER','TRUNCATE','REFERENCES','MAINTAIN') and recipient<>'public' and a.add_back then
     if a.entry->>'kind'='default' then
       execute format('alter default privileges for role postgres in schema public grant %s on tables to %s',verb,recipient);
       continue;
     elsif a.entry->>'kind'='table' then
       target := format('table public.%I',a.entry->>'obj');
     else raise exception 'Unknown ACL kind'; end if;
   else raise exception 'Unexpected Release 2 privilege'; end if;
   if a.add_back then execute format('grant %s on %s to %s',verb,target,recipient);
   else execute format('revoke %s on %s from %s',verb,target,recipient); end if;
 end loop;
 select state into strict actual from pg_temp.r2_state;
 if actual is distinct from prior then raise exception 'Original security metadata not restored'; end if;
end $restore$;
drop view pg_temp.r2_state;
drop table garmin_r2_backup.snapshot;
drop schema garmin_r2_backup;
commit;
