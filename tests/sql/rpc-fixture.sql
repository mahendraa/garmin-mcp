-- Synthetic dependencies for compiling the proposed RPC guards.
create role authenticated;
create role anon;
create schema auth;
create function auth.jwt() returns jsonb language sql stable as
$$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
grant usage on schema auth to authenticated, anon;
create table auth.users(id uuid, email text, email_confirmed_at timestamptz);
create table public.profiles(id uuid, display_name text, group_id uuid, role text,
  access_status text, access_updated_at timestamptz, access_updated_by uuid);
create table public.groups(id uuid, name text, is_active boolean, coach_user_id uuid);
create table public.runners(user_id uuid, group_id uuid);
create function public.is_admin() returns boolean language sql as $$ select true $$;
create function public.can_manage_group(uuid) returns boolean language sql as $$ select true $$;
create function auth.uid() returns uuid language sql stable as
$$ select (auth.jwt() ->> 'sub')::uuid $$;
