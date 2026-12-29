-- Synthetic PostgreSQL fixture. Never run against a real project.
create role authenticated;
create role garmin_sync;
create schema auth;
create function auth.jwt() returns jsonb language sql stable as
$$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
grant usage on schema auth to authenticated, garmin_sync;
grant execute on function auth.jwt() to authenticated, garmin_sync;
do $$
declare t text;
begin
  foreach t in array array['activities','activity_splits','activity_details',
                           'garmin_connections','sync_requests','runners',
                           'profiles','groups','daily_mileage','weekly_mileage','time_trials','workouts'] loop
    execute format('create table public.%I (id integer primary key, value integer not null)', t);
    execute format('insert into public.%I values (1, 10)', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated, garmin_sync', t);
    execute format('create policy baseline on public.%I for all to authenticated using (true) with check (true)', t);
    execute format('create policy worker on public.%I for all to garmin_sync using (true) with check (true)', t);
  end loop;
end $$;
