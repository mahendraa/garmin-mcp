-- Read-only inventory for an independently approved target review. No runner records.
begin read only;
set local search_path = pg_catalog, public;
select current_database(), current_user, current_setting('server_version_num') as version,
       to_regnamespace('garmin_r2_backup') as existing_snapshot_schema;
select c.relname, c.relowner::regrole, c.relrowsecurity, c.relforcerowsecurity, c.relacl
from pg_class c where c.relnamespace='public'::regnamespace and c.relkind in ('r','p','v','m','f')
order by c.relname;
select attrelid::regclass,attname,attacl from pg_attribute where attacl is not null
and attrelid in (select oid from pg_class where relnamespace='public'::regnamespace)
and not attisdropped order by 1,2;
select tablename,policyname,roles,cmd,permissive,qual,with_check from pg_policies
where schemaname='public' order by 1,2;
select oid::regprocedure,proowner::regrole,prosecdef,proacl,md5(prosrc) as body_id,
       pg_get_functiondef(oid) as definition
from pg_proc where pronamespace='public'::regnamespace and prokind='f' order by 1;
select defaclrole::regrole,defaclnamespace::regnamespace,defaclobjtype,defaclacl
from pg_default_acl where defaclnamespace in (0,'public'::regnamespace) order by 1,2,3;
select rolname,rolsuper,rolbypassrls,has_schema_privilege(oid,'public','CREATE') as can_create,
       array(select r.rolname from pg_roles r where r.oid<>p.oid and pg_has_role(p.oid,r.oid,'MEMBER')) as memberships
from pg_roles p where rolname in ('anon','authenticated','garmin_sync','service_role');
rollback;
