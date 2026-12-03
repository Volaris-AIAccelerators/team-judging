-- Team judging schema. Safe to re-run in the Supabase SQL editor.
-- The page talks to the database only through the RPCs and views below,
-- using the public anon key. The raw table is not reachable by anon.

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

-- Privileges (repeatable).
revoke all on function public.clean_judge_name(text) from public, anon, authenticated;
revoke all on function public.normalize_judge_name(text) from public, anon, authenticated;
revoke all on function public.submit_score(text, int, int, int) from public, anon, authenticated;
revoke all on function public.my_scores(text) from public, anon, authenticated;
grant execute on function public.submit_score(text, int, int, int) to anon, authenticated;
grant execute on function public.my_scores(text) to anon, authenticated;

revoke all on public.leaderboard from public, anon, authenticated;
revoke all on public.judge_stats from public, anon, authenticated;
grant select on public.leaderboard to anon, authenticated;
grant select on public.judge_stats to anon, authenticated;
