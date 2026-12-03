-- =====================================================================
-- LOCAL / SCRATCH PROJECT ONLY.
-- This script sets and then deletes the leaderboard password and
-- writes/deletes test scores. NEVER run it on the live project.
-- =====================================================================
-- Manual verification for supabase/schema.sql.
-- Run each statement in order in a scratch Supabase project or local psql.
-- Many statements below are expected to error, so do not use ON_ERROR_STOP.

-- 0. Guard: refuse to run if a leaderboard password is already set (section 14
-- would overwrite it and the final cleanup would delete it) or if any scores
-- exist (section 18 tests clear_all_scores, which deletes every row).
-- Safe on an older database where app_settings does not exist yet.
-- The raise stops a batch run (SQL editor). psql keeps going after an error,
-- so the guard also leaves a session marker (temp table) that the steps which
-- set the password, clear all scores or delete the password require.
do $$
begin
  drop table if exists pg_temp.checks_guard_ok;
  if to_regclass('public.app_settings') is not null then
    if exists (select 1 from public.app_settings where key = 'leaderboard_password_hash') then
      raise exception 'checks.sql refuses to run: a leaderboard password is already set and would be overwritten and deleted';
    end if;
  end if;
  if to_regclass('public.scores') is not null then
    if exists (select 1 from public.scores) then
      raise exception 'checks.sql refuses to run: scores exist and section 18 would delete them all';
    end if;
  end if;
  create temp table checks_guard_ok (ok boolean);
end $$;

-- 1. Save, then re-save with different case/spacing.
select submit_score('Test One', 1, 2, 4);
select submit_score(' test  one', 1, 2, 3);
select * from scores where judge_key = 'test one' and team = 2;
-- Expected: exactly ONE row, rating = 3, judge_key = 'test one'.

-- 2. Judge scoring their own team is stored but excluded from the leaderboard.
select submit_score('Test One', 1, 1, 4);
select * from scores where judge_key = 'test one' and team = 1;
-- Expected: one row saved (rating 4).
select * from leaderboard where team = 1;
-- Expected: no rows (team 1 has no entry).

-- 3. Out-of-range rating is rejected.
select submit_score('Test One', 1, 2, 5);
-- Expected: ERROR (scores_rating_check violation).

-- 4. Empty name is rejected.
select submit_score('   ', 1, 2, 2);
-- Expected: ERROR (name must not be empty).

-- 5. Lookup by normalized name.
select * from my_scores('TEST ONE');
-- Expected: two rows: (team 1, rating 4, judge_team 1) and (team 2, rating 3, judge_team 1).

-- 6. Whitespace-only names (tab, newline) are rejected like blank ones.
select submit_score(E'\t', 1, 2, 2);
-- Expected: ERROR (name must not be empty).
select submit_score(E'\n', 1, 2, 2);
-- Expected: ERROR (name must not be empty).

-- 7. Leading/trailing tabs and newlines normalize to the same judge key.
select submit_score(E'\tTest One\n', 1, 2, 3);
select count(*) from scores where judge_key = 'test one' and team = 2;
-- Expected: count = 1 (no duplicate row, no key with leading/trailing space).
select count(*) from scores where judge_key <> btrim(judge_key);
-- Expected: count = 0.

-- 8. Negative and non-integer ratings are rejected.
select submit_score('Test One', 1, 2, -1);
-- Expected: ERROR (scores_rating_check violation).
select submit_score('Test One', 1, 2, 2.5);
-- Expected: ERROR (2.5 is numeric, there is no matching submit_score(text,int,int,numeric)).

-- 9. Aggregates.
select * from leaderboard;
-- Expected: one row for team 2, avg_rating 3, judge_count 1 (assuming no other data).
select * from judge_stats;
-- Expected: judge_count = 1 (assuming no other data).

-- 10. Lockdown: anon cannot touch the raw table but can read judge_stats.
-- The role switch is reset immediately after, so later statements run normally.
set role anon;
select * from scores;
-- Expected: ERROR permission denied for table scores.
select * from judge_stats;
-- Expected: works (judge_count = 1). The leaderboard view is locked down in section 19.
reset role;

-- 11. Name length cap (80 characters after normalization).
select submit_score(repeat('a', 81), 1, 2, 2);
-- Expected: ERROR (name too long).
select submit_score(repeat('b', 80), 1, 2, 2);
select count(*) from scores where judge_key = repeat('b', 80);
-- Expected: count = 1 (exactly 80 characters is allowed).

-- Admin RPCs (get_leaderboard, export_scores, clear_all_scores) return jsonb
-- and never raise on auth failure. They allow one wrong-password evaluation per
-- 3 seconds, globally. Most sections below lift the throttle with
--   delete from app_settings where key = 'admin_last_failed_at';
-- (marked "lift") instead of waiting. Sections marked SLEEP really wait.
-- Throwaway test values only: the real password is never written here.

-- 12. Before any password is set every admin call fails closed (wrong_password).
delete from app_settings where key = 'admin_last_failed_at'; -- lift
select get_leaderboard('anything');
-- Expected: {"status": "wrong_password"}
delete from app_settings where key = 'admin_last_failed_at'; -- lift
select get_leaderboard('');
-- Expected: {"status": "wrong_password"}
delete from app_settings where key = 'admin_last_failed_at'; -- lift
select get_leaderboard(null);
-- Expected: {"status": "wrong_password"}
delete from app_settings where key = 'admin_last_failed_at'; -- lift
select get_leaderboard('   ');
-- Expected: {"status": "wrong_password"}
delete from app_settings where key = 'admin_last_failed_at'; -- lift
select export_scores('anything');
-- Expected: {"status": "wrong_password"}
delete from app_settings where key = 'admin_last_failed_at'; -- lift
select clear_all_scores('anything');
-- Expected: {"status": "wrong_password"}
select count(*) > 0 as scores_still_there from scores;
-- Expected: scores_still_there = true (nothing was deleted).

-- 13. Too-short passwords are rejected (this one still raises: it is owner-only).
select set_leaderboard_password('short');
-- Expected: ERROR (password too short).

-- 14. Set the test password, then read through get_leaderboard.
-- Expectations below assume an empty database apart from the rows above (like section 9).
do $$
begin
  if to_regclass('pg_temp.checks_guard_ok') is null then
    raise exception 'checks.sql refuses to set the password: guard in section 0 did not pass';
  end if;
  perform set_leaderboard_password('test-pass-1234');
end $$;
-- Expected: DO (OK).
select submit_score('ZZ PW Test', 1, 2, 4);
select submit_score('zz pw test', 1, 3, 2);
select submit_score('zz pw test', 1, 1, 4);
delete from app_settings where key = 'admin_last_failed_at'; -- lift
select get_leaderboard('test-pass-1234');
-- Expected: {"status": "ok", "rows": [{"team": 2, "avg_rating": 3.0000000000000000, "judge_count": 3},
--            {"team": 3, "avg_rating": 2.0000000000000000, "judge_count": 1}]}
-- Rows for teams 2 and 3 only, ordered by team (team 1 is the judge's own team and is excluded).
select r = (select jsonb_build_object('status', 'ok', 'rows', coalesce(jsonb_agg(
                jsonb_build_object('team', team, 'avg_rating', avg_rating, 'judge_count', judge_count)
                order by team), '[]'::jsonb))
              from leaderboard) as same_as_view
  from (select get_leaderboard('test-pass-1234') as r) q;
-- Expected: same_as_view = true.
select get_leaderboard(' test-pass-1234 ')->>'status' as status;
-- Expected: status = ok (surrounding whitespace is trimmed).
select get_leaderboard('Test-pass-1234');
-- Expected: {"status": "wrong_password"} (the check is case-sensitive).

-- 15. The stored value must be a bcrypt hash (cost 08), never the plain text.
select value like '$2a$08$%' and value <> 'test-pass-1234' as is_hash
  from app_settings where key = 'leaderboard_password_hash';
-- Expected: is_hash = true.

-- 16. SLEEP (about 3 s). Throttle: one wrong password per 3 seconds.
delete from app_settings where key = 'admin_last_failed_at'; -- lift
-- 16a. A correct password never starts a lock.
select get_leaderboard('test-pass-1234')->>'status' as status;
-- Expected: status = ok
select get_leaderboard('test-pass-1234')->>'status' as status;
-- Expected: status = ok (immediately again, not throttled)
select value = '0' as no_failure_recorded from app_settings where key = 'admin_last_failed_at';
-- Expected: no_failure_recorded = true.
-- 16b. A wrong password records the failure and starts the lock.
select get_leaderboard('wrong-pass-1')->>'status' as status;
-- Expected: status = wrong_password
create temp table checks_lock0 as
  select value as v from app_settings where key = 'admin_last_failed_at';
select v <> '0' as failure_recorded from checks_lock0;
-- Expected: failure_recorded = true (the failure is committed, not rolled back).
-- Right away, even the CORRECT password is refused, for all three RPCs.
select r->>'status' as status, (r->>'retry_after_ms')::int between 1 and 3000 as ms_in_range
  from (select get_leaderboard('test-pass-1234') as r) q;
-- Expected: status = too_many_attempts, ms_in_range = true.
select r->>'status' as status, (r->>'retry_after_ms')::int between 1 and 3000 as ms_in_range
  from (select export_scores('test-pass-1234') as r) q;
-- Expected: status = too_many_attempts, ms_in_range = true.
begin; -- rolled back: a bug here must never delete scores
select r->>'status' as status, (r->>'retry_after_ms')::int between 1 and 3000 as ms_in_range
  from (select clear_all_scores('test-pass-1234') as r) q;
rollback;
-- Expected: status = too_many_attempts, ms_in_range = true.
select count(*) > 0 as scores_still_there from scores;
-- Expected: scores_still_there = true (the throttled clear deleted nothing).
select value = (select v from checks_lock0) as lock_not_extended
  from app_settings where key = 'admin_last_failed_at';
-- Expected: lock_not_extended = true (throttled attempts do not move the stored time).
-- 16c. The window is measured from the FIRST failure: a throttled attempt at +2 s
-- must not extend it, so a correct attempt at +3.1 s succeeds.
select pg_sleep(2);
select r->>'status' as status, (r->>'retry_after_ms')::int between 1 and 1000 as ms_le_1000
  from (select get_leaderboard('wrong-pass-2') as r) q;
-- Expected: status = too_many_attempts, ms_le_1000 = true (a wrong password inside the window is not evaluated).
select value = (select v from checks_lock0) as lock_not_extended
  from app_settings where key = 'admin_last_failed_at';
-- Expected: lock_not_extended = true.
select pg_sleep(1.1);
select get_leaderboard('test-pass-1234')->>'status' as status;
-- Expected: status = ok (3.1 s after the failure; the attempt at +2 s did not extend the lock).
-- 16d. After the window a wrong password is evaluated (and recorded) again.
select get_leaderboard('wrong-pass-3')->>'status' as status;
-- Expected: status = wrong_password
drop table checks_lock0;

-- 17. Export. Extra judges for ordering and blanks, then read it back.
delete from app_settings where key = 'admin_last_failed_at'; -- lift
select submit_score('Amy Own', 3, 3, 4);
select submit_score('Amy Own', 3, 5, 1);
select exists (select 1 from scores where judge_key = 'zz pw test' and team = 1 and rating = 4) as own_rating_saved;
-- Expected: own_rating_saved = true (stored, but must be blank in the export).
select e->>'name' as name, e->>'team' as team, e->'scores' as scores
  from jsonb_array_elements(export_scores('test-pass-1234')->'rows') with ordinality as t(e, n)
 order by n;
-- Expected (ordered by lower(name); own team and unscored teams are null; 6 elements, index 0 = team 1):
--   Amy Own    | 3 | [null, null, null, null, 1, null]    (only own team + team 5 scored)
--   bbbb...    | 1 | [null, 2, null, null, null, null]    (80 b's)
--   Test One   | 1 | [null, 3, null, null, null, null]    (own team 1 rating 4 saved, still null)
--   zz pw test | 1 | [null, 4, 2, null, null, null]       (name from the latest save; own rating blanked)
select export_scores('test-pass-1234')->>'status' as status;
-- Expected: status = ok
select export_scores('wrong-pass-4');
-- Expected: {"status": "wrong_password"}
select r->>'status' as status from (select export_scores('test-pass-1234') as r) q;
-- Expected: status = too_many_attempts (a wrong attempt just happened).

-- 18. SLEEP (about 3 s). Clear all scores. Every call with the correct password that
-- is not meant to delete (or is checked for not deleting) runs inside begin/rollback,
-- and the one real clear needs the section 0 marker.
delete from app_settings where key = 'admin_last_failed_at'; -- lift
select clear_all_scores('wrong-pass-5');
-- Expected: {"status": "wrong_password"}
select count(*) as scores_left from scores;
-- Expected: scores_left = 8 (nothing deleted: wrong password).
begin; -- rolled back: a bug here must never delete scores
select clear_all_scores('test-pass-1234');
rollback;
-- Expected: {"status": "too_many_attempts", "retry_after_ms": <1..3000>} (nothing deleted).
select count(*) as scores_left from scores;
-- Expected: scores_left = 8.
select pg_sleep(3.1);
do $$
begin
  if to_regclass('pg_temp.checks_guard_ok') is null then
    raise exception 'checks.sql refuses to clear scores: guard in section 0 did not pass';
  end if;
  create temp table checks_clear_result as select clear_all_scores('test-pass-1234') as r;
end $$;
select r from checks_clear_result;
-- Expected: {"status": "ok", "deleted": 8}
drop table checks_clear_result;
select count(*) as scores_left from scores;
-- Expected: scores_left = 0.
select get_leaderboard('test-pass-1234');
-- Expected: {"status": "ok", "rows": []}
select export_scores('test-pass-1234');
-- Expected: {"status": "ok", "rows": []}
begin; -- rolled back
select clear_all_scores('test-pass-1234');
rollback;
-- Expected: {"status": "ok", "deleted": 0}

-- 19. Lockdown: privileges for anon (the public anon key).
select p.proname,
       has_function_privilege('anon', p.oid, 'execute') as anon_can_execute,
       has_function_privilege('authenticated', p.oid, 'execute') as authenticated_can_execute
  from pg_proc p
 where p.pronamespace = 'public'::regnamespace
   and p.proname in ('check_admin_password', 'clear_all_scores', 'export_scores',
                     'get_leaderboard', 'set_leaderboard_password')
 order by p.proname;
-- Expected: check_admin_password f/f, clear_all_scores t/t, export_scores t/t,
--           get_leaderboard t/t, set_leaderboard_password f/f.
delete from app_settings where key = 'admin_last_failed_at'; -- lift
set role anon;
select * from leaderboard;
-- Expected: ERROR permission denied for view leaderboard.
select * from app_settings;
-- Expected: ERROR permission denied for table app_settings.
select set_leaderboard_password('hacked-pass-99');
-- Expected: ERROR permission denied for function set_leaderboard_password.
select check_admin_password('test-pass-1234');
-- Expected: ERROR permission denied for function check_admin_password.
select * from judge_stats;
-- Expected: works (returns a judge_count row, 0).
select get_leaderboard('test-pass-1234')->>'status' as status;
-- Expected: status = ok (anon can call it with the correct password).
select export_scores('test-pass-1234')->>'status' as status;
-- Expected: status = ok
select submit_score('zz pw test', 1, 2, 3);
begin; -- rolled back
select clear_all_scores('test-pass-1234');
rollback;
-- Expected: {"status": "ok", "deleted": 1} (anon can clear with the correct password).
select get_leaderboard('wrong')->>'status' as status;
-- Expected: status = wrong_password (and no exception).
select get_leaderboard('test-pass-1234')->>'status' as status;
-- Expected: status = too_many_attempts (the throttle is global, anon included).
reset role;
delete from app_settings where key = 'admin_last_failed_at'; -- lift
select get_leaderboard('test-pass-1234')->>'status' as status;
-- Expected: status = ok ('hacked-pass-99' above did not change the password).

-- Concurrency (needs two psql sessions started at the same moment; not scriptable
-- in this file). With the password set and the throttle lifted, run
--   select get_leaderboard('wrong-concurrent')->>'status';
-- in both sessions at once. Expected: exactly one wrong_password and one
-- too_many_attempts (never two wrong_password), because the second call waits
-- on the lock row and then sees the recorded failure.

-- 20. Cleanup.
-- (The anon clear in section 19 was rolled back, so the 'zz pw test' row is still here.)
delete from scores where judge_key = 'test one';
delete from scores where judge_key = repeat('b', 80);
delete from scores where judge_key in ('zz pw test', 'amy own');
delete from app_settings where key = 'admin_last_failed_at';
do $$
begin
  if to_regclass('pg_temp.checks_guard_ok') is null then
    raise exception 'checks.sql refuses to delete the password: guard in section 0 did not pass';
  end if;
  delete from public.app_settings where key = 'leaderboard_password_hash';
end $$;
drop table if exists pg_temp.checks_guard_ok;
