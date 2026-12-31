-- Disposable rpc-fixture database only.
begin;
insert into auth.users(id) values ('00000000-0000-0000-0000-000000000001'),
                                  ('00000000-0000-0000-0000-000000000002');
insert into public.runners(user_id) select id from auth.users;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-000000000001","client_id":"test"}';
do $$
begin
  perform public.delete_my_account();
  raise exception 'OAuth deletion succeeded';
exception when insufficient_privilege then
  if sqlerrm <> 'OAuth clients cannot use this function' then raise; end if;
end $$;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-000000000001"}';
select public.delete_my_account();
reset role;
do $$
begin
  if (select count(*) from auth.users) <> 1 or (select count(*) from public.runners) <> 1
     or not exists (select from auth.users u join public.runners r on r.user_id = u.id
                    where u.id = '00000000-0000-0000-0000-000000000002') then
    raise exception 'Direct deletion affected the wrong account';
  end if;
end $$;
rollback;
