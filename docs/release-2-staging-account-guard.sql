-- Staging only. Preserve the reviewed 0006 body, owner, ACL and search path.
do $patch$
declare
  target regprocedure := 'public.delete_my_account()'::regprocedure;
  original text;
begin
  select pg_get_functiondef(oid) into strict original from pg_proc
  where oid = target and prosecdef and prorettype = 'void'::regtype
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
