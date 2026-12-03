-- Manual verification for supabase/schema.sql.
-- Run each statement in order in the Supabase SQL editor (or psql).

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

-- 10. Lockdown: anon cannot touch the raw table but can read the views.
-- The role switch is reset immediately after, so later statements run normally.
set role anon;
select * from scores;
-- Expected: ERROR permission denied for table scores.
select * from leaderboard;
-- Expected: works (one row for team 2).
reset role;

-- 11. Name length cap (80 characters after normalization).
select submit_score(repeat('a', 81), 1, 2, 2);
-- Expected: ERROR (name too long).
select submit_score(repeat('b', 80), 1, 2, 2);
select count(*) from scores where judge_key = repeat('b', 80);
-- Expected: count = 1 (exactly 80 characters is allowed).

-- 12. Cleanup.
delete from scores where judge_key = 'test one';
delete from scores where judge_key = repeat('b', 80);
