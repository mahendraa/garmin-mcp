-- Run after the draft policy against the synthetic fixture only.
set role authenticated;
select set_config('request.jwt.claims', '{"client_id":"test-client"}', false);
do $$
declare t text; n integer;
begin
  foreach t in array array['activities','activity_splits','activity_details',
                           'garmin_connections','sync_requests','runners',
                           'profiles','groups','daily_mileage','weekly_mileage','time_trials','workouts'] loop
    execute format('select count(*) from public.%I', t) into n;
    if n <> 1 then raise exception 'OAuth select failed for %', t; end if;
    execute format('update public.%I set value = 20 where id = 1', t);
    get diagnostics n = row_count;
    if n <> 0 then raise exception 'OAuth update allowed for %', t; end if;
    execute format('delete from public.%I where id = 1', t);
    get diagnostics n = row_count;
    if n <> 0 then raise exception 'OAuth delete allowed for %', t; end if;
    begin
      execute format('insert into public.%I values (2, 20)', t);
      raise exception 'OAuth insert allowed for %', t;
    exception when insufficient_privilege then null;
    end;
  end loop;
end $$;
select set_config('request.jwt.claims', '{}', false);
do $$
declare t text; n integer;
begin
  foreach t in array array['activities','activity_splits','activity_details',
                           'garmin_connections','sync_requests','runners',
                           'profiles','groups','daily_mileage','weekly_mileage','time_trials','workouts'] loop
    execute format('update public.%I set value = 30 where id = 1', t);
    get diagnostics n = row_count;
    if n <> 1 then raise exception 'Direct update denied for %', t; end if;
  end loop;
end $$;
reset role;
set role garmin_sync;
do $$
declare t text; n integer;
begin
  foreach t in array array['activities','activity_splits','activity_details',
                           'garmin_connections','sync_requests','runners',
                           'profiles','groups','daily_mileage','weekly_mileage','time_trials','workouts'] loop
    execute format('update public.%I set value = 40 where id = 1', t);
    get diagnostics n = row_count;
    if n <> 1 then raise exception 'Worker update denied for %', t; end if;
  end loop;
end $$;
reset role;
