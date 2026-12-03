-- Team judging schema. Safe to re-run in the Supabase SQL editor.
-- The page talks to the database only through the RPCs and views below,
-- using the public anon key. The raw table is not reachable by anon.
-- The admin features (leaderboard, results export, clear all scores) are
-- reachable only through get_leaderboard / export_scores / clear_all_scores,
-- which check a shared password against a bcrypt hash in app_settings.
-- Auth failures never raise (a raise would roll back the recorded failed
-- attempt); the RPCs return jsonb with a status instead. At most one wrong
-- password is evaluated every 3 seconds, globally.
-- This file never inserts or overwrites the password hash or the throttle
-- row: set the password once with select set_leaderboard_password('...');
-- (run by the project owner only).

-- pgcrypto lives in schema "extensions" on Supabase; create it for plain Postgres too.
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

create table if not exists public.scores (
  judge_key  text        not null,
  judge_name text        not null,
  judge_team int         not null check (judge_team between 1 and 6),
  team       int         not null check (team between 1 and 6),
  rating     int         not null check (rating between 0 and 4),
  updated_at timestamptz not null default now(),
  primary key (judge_key, team)
);

-- RLS on with no policies: nothing is readable or writable through the API.
alter table public.scores enable row level security;
revoke all on table public.scores from anon, authenticated;

-- Name handling, matching logic.js normalizeName (trim, collapse inner
-- whitespace, lowercase). Collapse FIRST, then trim, so leading/trailing
-- tabs and newlines are removed too (btrim alone only strips spaces).
create or replace function public.clean_judge_name(p_name text)
returns text
language sql
immutable
set search_path = public
as $$
  select btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
$$;

create or replace function public.normalize_judge_name(p_name text)
returns text
language sql
immutable
set search_path = public
as $$
  select lower(public.clean_judge_name(p_name));
$$;

create or replace function public.submit_score(
  p_name text,
  p_judge_team int,
  p_team int,
  p_rating int
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_key text := public.normalize_judge_name(p_name);
begin
  if v_key = '' then
    raise exception 'name must not be empty';
  end if;
  if length(v_key) > 80 then
    raise exception 'name too long';
  end if;

  insert into public.scores (judge_key, judge_name, judge_team, team, rating, updated_at)
  values (v_key, public.clean_judge_name(p_name), p_judge_team, p_team, p_rating, now())
  on conflict (judge_key, team) do update
    set judge_name = excluded.judge_name,
        judge_team = excluded.judge_team,
        rating     = excluded.rating,
        updated_at = excluded.updated_at;

  -- Keep the judge's own team consistent across all of their rows.
  update public.scores
     set judge_team = p_judge_team
   where judge_key = v_key
     and judge_team <> p_judge_team;
end;
$$;

create or replace function public.my_scores(p_name text)
returns table (team int, rating int, judge_team int)
language sql
security definer
set search_path = public
as $$
  select s.team, s.rating, s.judge_team
    from public.scores s
   where s.judge_key = public.normalize_judge_name(p_name)
   order by s.team;
$$;

-- Settings store (holds the leaderboard password hash). RLS on with no
-- policies and no grants: unreachable through the API.
create table if not exists public.app_settings (
  key   text primary key,
  value text not null
);
alter table public.app_settings enable row level security;
revoke all on table public.app_settings from public, anon, authenticated;

-- Views run with the owner's privileges (no security_invoker), which lets
-- anon read these aggregates without any grant on public.scores.
create or replace view public.leaderboard as
  select team,
         avg(rating)::numeric as avg_rating,
         count(*)::int        as judge_count
    from public.scores
   where judge_team <> team
   group by team;

create or replace view public.judge_stats as
  select count(distinct judge_key)::int as judge_count
    from public.scores;

-- Internal helper shared by the admin RPCs (not callable by anon).
-- Returns null when the password is accepted, otherwise the jsonb status to
-- hand back: {"status":"too_many_attempts","retry_after_ms":n} or
-- {"status":"wrong_password"}. It never raises on auth failure, so the
-- recorded failure is committed with the calling RPC.
-- Throttle: a wrong password stores the time (epoch ms) under
-- app_settings key 'admin_last_failed_at'. Any attempt less than 3000 ms after
-- that returns too_many_attempts without evaluating the password and without
-- moving the stored time. A correct password never records anything. The row
-- is locked (for update) until the transaction ends, so concurrent attempts
-- run one at a time and cannot both be evaluated inside the same window.
-- Unset hash, null, empty and whitespace-only passwords are wrong_password.
create or replace function public.check_admin_password(p_password text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  c_window_ms constant numeric := 3000;
  v_pw      text := btrim(coalesce(p_password, ''));
  v_hash    text;
  v_last    numeric;
  v_elapsed numeric;
begin
  -- Ensure the lock row exists ('0' = never failed). Not done in schema.sql
  -- so that schema.sql never writes throttle state.
  insert into public.app_settings (key, value)
  values ('admin_last_failed_at', '0')
  on conflict (key) do nothing;

  select coalesce(nullif(a.value, '')::numeric, 0) into v_last
    from public.app_settings a
   where a.key = 'admin_last_failed_at'
     for update;

  v_elapsed := floor(extract(epoch from clock_timestamp()) * 1000) - v_last;
  if v_elapsed < c_window_ms then
    return jsonb_build_object(
      'status', 'too_many_attempts',
      'retry_after_ms', greatest(1, least(3000, ceil(c_window_ms - v_elapsed)))::int
    );
  end if;

  select a.value into v_hash
    from public.app_settings a
   where a.key = 'leaderboard_password_hash';

  if v_pw = '' or v_hash is null or extensions.crypt(v_pw, v_hash) is distinct from v_hash then
    update public.app_settings
       set value = floor(extract(epoch from clock_timestamp()) * 1000)::bigint::text
     where key = 'admin_last_failed_at';
    return jsonb_build_object('status', 'wrong_password');
  end if;

  return null;
end;
$$;

-- Password-gated leaderboard. The return type changed from a table to jsonb,
-- which create or replace cannot do, hence the drop (grants are re-applied below).
drop function if exists public.get_leaderboard(text);
create function public.get_leaderboard(p_password text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_auth jsonb := public.check_admin_password(p_password);
begin
  if v_auth is not null then
    return v_auth;
  end if;

  return jsonb_build_object(
    'status', 'ok',
    'rows', coalesce(
      (select jsonb_agg(
                jsonb_build_object('team', l.team, 'avg_rating', l.avg_rating, 'judge_count', l.judge_count)
                order by l.team)
         from public.leaderboard l),
      '[]'::jsonb)
  );
end;
$$;

-- Deletes every score. Same password check and throttle as get_leaderboard.
-- "where true" because some API setups reject a DELETE without a WHERE clause.
create or replace function public.clear_all_scores(p_password text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_auth    jsonb := public.check_admin_password(p_password);
  v_deleted int;
begin
  if v_auth is not null then
    return v_auth;
  end if;

  delete from public.scores where true;
  get diagnostics v_deleted = row_count;
  return jsonb_build_object('status', 'ok', 'deleted', v_deleted);
end;
$$;

-- One row per judge for the CSV export. scores[0] is team 1 ... scores[5] is
-- team 6: the rating (0-4) or null. The judge's own team is always null, even
-- if a rating was saved for it. The name is the most recently saved display name.
create or replace function public.export_scores(p_password text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_auth jsonb := public.check_admin_password(p_password);
begin
  if v_auth is not null then
    return v_auth;
  end if;

  return jsonb_build_object(
    'status', 'ok',
    'rows', coalesce(
      (select jsonb_agg(
                jsonb_build_object('name', j.name, 'team', j.team, 'scores', j.scores)
                order by lower(j.name), j.name, j.judge_key)
         from (
           select s.judge_key,
                  (array_agg(s.judge_name order by s.updated_at desc))[1] as name,
                  max(s.judge_team) as team,
                  jsonb_build_array(
                    max(s.rating) filter (where s.team = 1 and s.judge_team <> 1),
                    max(s.rating) filter (where s.team = 2 and s.judge_team <> 2),
                    max(s.rating) filter (where s.team = 3 and s.judge_team <> 3),
                    max(s.rating) filter (where s.team = 4 and s.judge_team <> 4),
                    max(s.rating) filter (where s.team = 5 and s.judge_team <> 5),
                    max(s.rating) filter (where s.team = 6 and s.judge_team <> 6)
                  ) as scores
             from public.scores s
            group by s.judge_key
         ) j),
      '[]'::jsonb)
  );
end;
$$;

-- Owner-only: sets or rotates the leaderboard password (stores a bcrypt hash).
create or replace function public.set_leaderboard_password(p_password text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_pw text := btrim(coalesce(p_password, ''));
begin
  if length(v_pw) < 8 then
    raise exception 'password too short';
  end if;

  -- Cost 8: slows online guessing without making a flood of wrong-password calls too costly.
  insert into public.app_settings (key, value)
  values ('leaderboard_password_hash', extensions.crypt(v_pw, extensions.gen_salt('bf', 8)))
  on conflict (key) do update set value = excluded.value;
end;
$$;

-- Privileges (repeatable).
revoke all on function public.clean_judge_name(text) from public, anon, authenticated;
revoke all on function public.normalize_judge_name(text) from public, anon, authenticated;
revoke all on function public.submit_score(text, int, int, int) from public, anon, authenticated;
revoke all on function public.my_scores(text) from public, anon, authenticated;
grant execute on function public.submit_score(text, int, int, int) to anon, authenticated;
grant execute on function public.my_scores(text) to anon, authenticated;
revoke all on function public.check_admin_password(text) from public, anon, authenticated;
revoke all on function public.set_leaderboard_password(text) from public, anon, authenticated;
revoke all on function public.get_leaderboard(text) from public, anon, authenticated;
revoke all on function public.clear_all_scores(text) from public, anon, authenticated;
revoke all on function public.export_scores(text) from public, anon, authenticated;
grant execute on function public.get_leaderboard(text) to anon, authenticated;
grant execute on function public.clear_all_scores(text) to anon, authenticated;
grant execute on function public.export_scores(text) to anon, authenticated;

-- leaderboard stays unreadable by anon; get_leaderboard reads it as owner.
revoke all on public.leaderboard from public, anon, authenticated;
revoke all on public.judge_stats from public, anon, authenticated;
grant select on public.judge_stats to anon, authenticated;
