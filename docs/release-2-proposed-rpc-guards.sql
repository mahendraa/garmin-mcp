-- DRAFT ONLY. Generated from read-only live function definitions.
-- Compare definitions and grants with the target database before applying.
begin;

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

commit;
