set role authenticated;
select set_config('request.jwt.claims', '{"client_id":"test-client"}', false);
do $$
begin
  begin
    perform public.admin_assign_member(null, null, 'runner');
    raise exception 'OAuth assignment allowed';
  exception when insufficient_privilege then null; end;
  begin
    perform public.admin_delete_member(null, '');
    raise exception 'OAuth deletion allowed';
  exception when insufficient_privilege then null; end;
  begin
    perform public.set_runner_access(null, 'active');
    raise exception 'OAuth access update allowed';
  exception when insufficient_privilege then null; end;
  if exists (select 1 from public.list_runner_access()) or
     exists (select 1 from public.admin_member_emails()) then
    raise exception 'OAuth administrative read allowed';
  end if;
  if has_function_privilege('anon', 'public.list_runner_access()', 'EXECUTE') then
    raise exception 'Anonymous execution allowed';
  end if;
end $$;
reset role;
