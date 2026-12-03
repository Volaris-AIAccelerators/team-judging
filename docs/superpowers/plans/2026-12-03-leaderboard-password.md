# Leaderboard Password Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The leaderboard is readable only with a shared password that is checked in the database and never appears in the repo.

**Architecture:** A bcrypt hash lives in a locked-down table `app_settings`. A security-definer RPC `get_leaderboard(p_password)` returns the aggregates only when the password matches. Anon loses `select` on the `leaderboard` view. The page shows a lock panel on the Leaderboard tab and keeps an accepted password in localStorage.

**Tech Stack:** Postgres (pgcrypto), existing vanilla JS page, vendored supabase-js.

**Spec:** `docs/superpowers/specs/2026-12-03-leaderboard-password-design.md` (and the base spec `2026-12-03-team-judging-design.md`)

## Global Constraints

- **The real password never reaches an implementer, a file, a commit, a log or a README.** Implementers use the throwaway value `test-pass-1234` on a local Postgres only.
- The repo is public. `git grep` for the real password must find nothing (controller checks before pushing).
- pgcrypto objects are referenced as `extensions.crypt` / `extensions.gen_salt` (Supabase installs it in schema `extensions`). `schema.sql` runs `create schema if not exists extensions;` and `create extension if not exists pgcrypto with schema extensions;` so it also works on a plain local Postgres.
- `schema.sql` stays idempotent and **never inserts or overwrites a password hash**.
- Error contract: a wrong, empty, null or unset password makes `get_leaderboard` raise an exception whose message is exactly `wrong password`. The page keys off that message.
- Passwords are compared after `btrim` on both set and check. Minimum length 8 on set.
- `judge_stats` stays readable by anon. Existing judging flow (`submit_score`, `my_scores`) is unchanged.
- No build step, no framework. Files touched: `supabase/schema.sql`, `supabase/checks.sql`, `index.html`, `README.md`.

## Review Focus

- Password not yet set (no hash row): `get_leaderboard` must fail closed with `wrong password`, never return rows. Test in Task 1.
- Password with surrounding whitespace (`" test-pass-1234 "`) must work the same as without. Test in Task 1.
- Anon cannot read `app_settings`, cannot call `set_leaderboard_password`, and cannot `select` the `leaderboard` view. Test in Task 1.
- Re-running `schema.sql` after a password is set must keep the same password working. Test in Task 1.
- Stored password rotated while the page is polling: the Leaderboard tab returns to the lock panel and the stale password is forgotten, with no error loop. Check in Task 2.
- A network error (not a wrong password) while polling must keep the stored password and show the existing "Couldn't refresh" message, not the lock panel. Check in Task 2.
- The password never appears in the console, in the URL, or in the DOM after entry (the field is cleared). Check in Task 2.

---

### Task 1: Database (`supabase/schema.sql`, `supabase/checks.sql`)

**Files:**
- Modify: `supabase/schema.sql`
- Modify: `supabase/checks.sql`

**Interfaces:**
- Produces (Postgres, schema `public`):
  - Table `app_settings(key text primary key, value text not null)`. RLS enabled with no policies. All privileges revoked from `public`, `anon`, `authenticated`.
  - `get_leaderboard(p_password text) returns table(team int, avg_rating numeric, judge_count int)`. `security definer`, `search_path = public, extensions`. Raises `wrong password` unless `p_password` is non-null, non-empty after `btrim`, and `extensions.crypt(btrim(p_password), stored_hash) = stored_hash` for the row `key = 'leaderboard_password_hash'`. Same rows as the `leaderboard` view. Executable by `anon`, `authenticated`.
  - `set_leaderboard_password(p_password text) returns void`. `security definer`. Raises `password too short` if `length(btrim(p_password)) < 8`. Upserts `leaderboard_password_hash = extensions.crypt(btrim(p_password), extensions.gen_salt('bf'))`. NOT executable by `public`, `anon`, `authenticated`.
  - `select` on view `leaderboard` revoked from `anon` and `authenticated` (view itself is kept; `get_leaderboard` reads it as owner).

- [ ] **Step 1: Add the failing checks** to `supabase/checks.sql` (new numbered sections after the existing ones, cleanup stays last), in the existing style with expected results as comments, using password `test-pass-1234` and a throwaway judge `zz pw test`:
  1. Before any password is set: `select * from get_leaderboard('anything');` -> ERROR `wrong password`; same for `''` and `null`.
  2. `select set_leaderboard_password('short');` -> ERROR `password too short`.
  3. `select set_leaderboard_password('test-pass-1234');` -> OK. Then `get_leaderboard('test-pass-1234')` returns the same rows as `select team, avg_rating, judge_count from leaderboard` (after submitting scores for `zz pw test` incl. an own-team row, which must be excluded); `get_leaderboard(' test-pass-1234 ')` returns them too; `get_leaderboard('Test-pass-1234')` -> ERROR `wrong password`.
  4. Lockdown block (`set role anon` ... `reset role`, marking which lines must error): `select * from leaderboard;` -> permission denied; `select * from app_settings;` -> permission denied; `select set_leaderboard_password('hacked-pass-99');` -> permission denied; `select * from get_leaderboard('wrong');` -> ERROR `wrong password`; `select * from judge_stats;` -> works.
  5. Cleanup additions: delete `zz pw test` rows and `delete from app_settings where key = 'leaderboard_password_hash';`.
- [ ] **Step 2: Run against a local throwaway Postgres** (binaries `/opt/homebrew/opt/postgresql@14/bin`, temp dir outside the repo, roles `anon`/`authenticated` created in a bootstrap file kept outside the repo, deleted afterwards): current `schema.sql` then `checks.sql`. Expected: the new sections FAIL (functions missing).
- [ ] **Step 3: Implement in `schema.sql`:** the `extensions` schema and pgcrypto extension, the `app_settings` table with RLS and revokes, `get_leaderboard`, `set_leaderboard_password`, and the privilege lines (replace the existing `grant select on public.leaderboard to anon, authenticated;` with the revoke; keep `judge_stats` grant). Update the header comment. Never insert a hash.
- [ ] **Step 4: Verify:** run `schema.sql` twice (exit 0, second run only NOTICEs), then `checks.sql`; every result matches its comment. Also run: set password, re-run `schema.sql`, confirm `get_leaderboard('test-pass-1234')` still succeeds. Report actual output. Delete the cluster.
- [ ] **Step 5: Commit:** `feat: password-protect the leaderboard in the database`

### Task 2: Page lock panel and README (`index.html`, `README.md`)

**Files:**
- Modify: `index.html` (leaderboard panel markup + CSS, `createDb().leaderboard`, `refreshBoard`, `schedulePolling`, storage key, Submit button + confetti, own-team note removal)
- Modify: `logic.js` (add `canSubmit`), `tests/logic.test.js` (its tests)
- Modify: `README.md`

**Interfaces:**
- Consumes: RPC `get_leaderboard({p_password})` returning `[{team, avg_rating, judge_count}]` or an error with `message === "wrong password"`; existing `store` wrapper, `rankTeams`, `renderBoard`.
- Produces: `db.leaderboard(password: string): Promise<rows[]>` (replaces the old no-argument view read); localStorage key `LS_BOARD_PW`.

- [ ] **Step 1: Extend the stub harness** (outside the repo, from the earlier testing; fall back to writing a new one) so its data layer implements `leaderboard(password)` with password `stub-pass-1234`, throws an Error with message `wrong password` otherwise, can be told to "rotate" the password, and can simulate a network failure. Add the failing checks listed in Step 3 first.
- [ ] **Step 2: Implement** in `index.html`:
  - Leaderboard panel shows a lock panel when no accepted password exists: heading "Leaderboard is locked", a password input (`type=password`, `autocomplete=off`, label, Enter submits) and a "Show leaderboard" button. Style it with the existing dark theme.
  - On submit: call `db.leaderboard(entered)`. On success: save to `store` under `LS_BOARD_PW`, clear the input field, render the board, start polling. On `wrong password`: inline error "Wrong password", keep the panel, clear the field. On any other error: inline "Couldn't check the password. Try again." and keep the panel.
  - With a stored password: `refreshBoard` calls `db.leaderboard(stored)`. On `wrong password` -> forget the stored password, show the lock panel with "The password changed. Enter the new one." Other errors keep the existing "Couldn't refresh the leaderboard. Retrying..." behavior and keep the stored password.
  - A "Lock" button on the unlocked board forgets the password and shows the lock panel.
  - `schedulePolling`: on the board tab without a password, poll only the judge count (no `get_leaderboard` calls). With one, behave as today.
  - The password is never logged, never put in a URL, and the input is cleared after submit. Works when `localStorage` is blocked (kept in memory for the session).
  - **Remove the judge-facing own-team note** ("Your own team: saved but not counted on the leaderboard.", `#own-note`, its CSS and the JS that shows it). Judges must not be told the rule. Nothing else on the Score tab may mention it. (The Leaderboard-tab line "Judges' scores for their own team are not counted." stays; only people with the password see it.)
  - **Submit button with confetti (user request).** On the Score tab, when the judge has finished scoring — every team has a server-confirmed saved rating, OR every team EXCEPT the judge's own team does (the user's rule: "all 6, or the 5 not including their team") — and no team is in `saving` or `error` state, show a prominent "Submit my scores" button below the team card. It makes no server call (scores already autosave); it is reassurance. Pressing it: show "Thanks, your scores are submitted." and drop confetti from the top of the screen (a full-screen `<canvas>` overlay with `pointer-events: none`, pieces in the site's orange plus a few other bright colors, ~3 s, then the canvas is removed; plain JS, no library; cancels cleanly if pressed again). With `prefers-reduced-motion: reduce`, skip the animation and show only the message. The button hides again (or reverts to "Submit my scores") if a rating later changes to unsaved or a team becomes unsaved, and the message clears when any rating changes. Real `<button>`, keyboard accessible, message in an `aria-live="polite"` region, confetti canvas `aria-hidden="true"`. The finished-scoring condition is a pure helper in `logic.js`: `canSubmit(saved: Record<number, number>, judgeTeam: number | null): boolean` — true only if `judgeTeam` is an integer 1-6 and every team other than `judgeTeam` has an integer rating 0-4 in `saved` (a rating of 0 counts; the judge's own team may or may not be rated). Add unit tests in `tests/logic.test.js` first (RED, then GREEN): null team -> false; 5 others saved, own missing -> true; all 6 saved -> true; 4 others saved -> false; a rating of 0 counts as saved; own team rated but another missing -> false; out-of-range/NaN/non-integer ratings don't count; `judgeTeam` 0 or 7 -> false.
- [ ] **Step 3: Verify with the stub harness** (do NOT contact the real Supabase project; no real password): first visit shows the lock panel and no board; wrong password -> "Wrong password"; right password -> board renders and survives reload; Lock -> panel again; rotate password while polling -> back to the lock panel with the "password changed" message and the stale value removed from storage; network failure while unlocked -> "Couldn't refresh", still unlocked; blocked storage works for the session; Score tab judging flow unchanged (re-run the existing stub checks); the own-team note is gone (no element, no text anywhere judge-facing); the Submit button is absent until finished: with judge team 3, absent at 4 other teams saved, present at the 5 other teams saved (own team unrated), still present when the own team is also rated, absent when the own team is rated but one other team isn't, absent while any team is saving or in error (also check the team-change case: changing 'Your team' re-evaluates the button), press shows the thank-you message and spawns the confetti canvas which is removed afterwards and never blocks clicks, reduced-motion shows only the message, changing a rating clears the message; no console errors; `node --test tests/` passes. Take screenshots of the lock panel and the unlocked board at desktop and 375px width.
- [ ] **Step 4: Update `README.md`:** the leaderboard is password protected; the password is checked in the database and is not in the repo; how to change it (`select set_leaderboard_password('new password here');` in the Supabase SQL editor, min 8 characters); what judges see; the limits (shared password, unlimited guesses, plain-text copy in each organizer device's localStorage); results export unchanged (SQL editor runs as the owner); fix the existing `select * from leaderboard` snippet if it no longer works for the owner role (it still does as owner); update "leaderboard visible to everyone" statements. No password literal anywhere.
- [ ] **Step 5: Commit:** `feat: lock panel for the password-protected leaderboard`

---

## Controller rollout (not delegated; the real password never leaves the controller)

- [ ] Apply `supabase/schema.sql` to the live project via psql. Set the password with a heredoc on stdin (no file, no argv): `select set_leaderboard_password('<real password>');`.
- [ ] Verify with the anon key over REST: `GET /rest/v1/leaderboard` denied; `POST /rest/v1/rpc/get_leaderboard` with a wrong password fails with `wrong password`; with the right one succeeds (write a throwaway judge `zz pw smoke`, read, delete it). Run the vendored supabase-js smoke test again (judging flow unchanged).
- [ ] `git grep` the real password and the hash prefix: nothing. Push `main`, wait for the Pages build, load the live page headless, confirm the lock panel shows.

---

## Revision 1 (user request, supersedes earlier wording where they conflict)

The user asked: the leaderboard moves into an **Admin tab** that is password locked; only **one password attempt every 3 seconds**; and a **"Clear all scores" button with an "Are you sure?" pop-up window**.

### New server contract (replaces the exception-based `get_leaderboard`)
Auth failures must NOT raise exceptions: a raised exception rolls back the transaction, which would also undo the recording of the failed attempt. So both functions return `jsonb`:
- `get_leaderboard(p_password text) returns jsonb` — `{"status":"ok","rows":[{"team":int,"avg_rating":number,"judge_count":int}, ...]}` (rows ordered by team, same data as the old view incl. own-team exclusion), or `{"status":"wrong_password"}`, or `{"status":"too_many_attempts","retry_after_ms":int}`.
- `clear_all_scores(p_password text) returns jsonb` — `{"status":"ok","deleted":int}` after deleting every row in `scores`, or the same two error statuses (nothing deleted).
- Throttle (global, enforced in the database): a **wrong** password records the time (in `app_settings`, key `admin_last_failed_at`). Any attempt arriving less than 3000 ms after the last recorded failure returns `too_many_attempts` (with the remaining ms) WITHOUT evaluating the password and WITHOUT extending the lock. A correct password never records a failure. Rows are locked (`for update`) so concurrent attempts serialize. Unset password / empty / null / whitespace-only = wrong_password (fail closed, and it records a failure).
- `set_leaderboard_password` unchanged (min 8 chars, owner-only, bcrypt cost 8). An internal helper (not callable by anon) may hold the shared check.
- Both RPCs executable by `anon, authenticated`; everything else as before (view revoked, `app_settings` locked).

### Page changes (Task 2 additions)
- The tab is renamed **"Admin"** (was "Leaderboard"; keep ids/aria consistent). Locked: lock panel titled "Admin" with the password field. Unlocked: the existing leaderboard, a **Lock** button, and a danger-styled **"Clear all scores"** button.
- 3-second cooldown in the page too: after any submitted attempt the "Unlock" button is disabled for 3 s with a visible countdown ("Try again in 2s"); a `too_many_attempts` response uses `retry_after_ms` for the countdown and shows "Too many attempts. Try again in Ns."; `wrong_password` shows "Wrong password".
- Polling with a stored password: `wrong_password` -> forget it and show the lock panel ("The password changed. Enter the new one."); `too_many_attempts` -> keep the password, silently retry on the next poll; network/other errors -> existing "Couldn't refresh" message, keep the password.
- **Clear all scores** opens a modal confirmation window (native `<dialog>` with `showModal()`, backdrop, focus moves to **Cancel**, Esc and backdrop-click cancel, focus returns to the button): title "Clear all scores?", text "This permanently deletes every judge's scores and cannot be undone.", buttons **Cancel** and **Yes, delete everything** (danger). Confirm calls `db.clearAllScores(password)`; on `ok` show "All scores cleared (N deleted)." and refresh the board (now empty); on `wrong_password` go back to the lock panel; on `too_many_attempts` show "Too many attempts. Try again in Ns."; on network error show an inline error and keep the dialog closed. The button is disabled while the request runs.
- Data layer: `db.leaderboard(password)` and `db.clearAllScores(password)` return the parsed `jsonb`; supabase RPC errors (network/HTTP) still throw.
- The Score tab live indicator ("Live · N judges scoring") is unchanged. Judges' open pages keep showing their old ratings after a clear until they reload (accepted; README must say so).

### Task 3: Database rework (`supabase/schema.sql`, `supabase/checks.sql`) — runs after Task 2, same implementer as Task 1
Implement the contract above. New/changed checks (local throwaway Postgres only, throwaway password `test-pass-1234`, keep the LOCAL-ONLY warning + guard): correct password -> status ok with the same rows as before (own-team excluded); wrong -> `wrong_password`; **a second attempt within 3 s (even with the correct password) -> `too_many_attempts` with `retry_after_ms` between 1 and 3000 and the lock not extended**; after 3 s a correct attempt -> ok; a correct password never starts a lock; unset/empty/null/whitespace -> `wrong_password`; `clear_all_scores` with a wrong password deletes nothing, with the right one deletes everything and returns the count, and the throttle applies to it too; anon can call both and nothing else (view still denied, `app_settings` denied, `set_leaderboard_password` denied); schema.sql idempotent and never inserts/overwrites a password or the throttle row's meaning; concurrent attempts don't both evaluate inside the window (test with two sessions started together). Use `pg_sleep(3.1)` in checks where a wait is needed and mark those sections.

---

## Revision 2 (user request): Export results (CSV) in the Admin panel

The user asked for an export in the admin panel so everyone's votes can be downloaded as a CSV: `name,team,team1_score,team2_score,...,team6_score`, with the score for the judge's own team **left blank**.

### Server (adds to Task 3)
- `export_scores(p_password text) returns jsonb` — same auth + throttle as the other two admin RPCs (shared helper; failures return `{"status":"wrong_password"}` / `{"status":"too_many_attempts","retry_after_ms":n}`, never raise). On success: `{"status":"ok","rows":[{"name":text,"team":int,"scores":[s1,s2,s3,s4,s5,s6]}, ...]}` — one row per judge (display name as stored in `judge_name`), ordered by `lower(name)` then name; `scores` is always a 6-element array (index 0 = team 1) of int 0-4 or `null`; **the element for the judge's own team is always `null`** (blanked on the server, even if a rating was saved for it); teams the judge didn't score are `null`. Same privileges as the other RPCs (executable by anon, authenticated). New checks in `checks.sql` (local only): own-team element is null even when a rating exists; unscored teams are null; ordering; wrong password / throttle statuses; a judge with only some teams scored appears with nulls; empty table -> `rows: []`.

### Page (adds to Task 2)
- Unlocked Admin panel gets an **"Export results"** button (next to Lock / Clear all scores, not danger-styled). Click -> `db.exportScores(password)` -> builds the CSV in the browser and downloads it as `team-judging-results-YYYY-MM-DD.csv` (local date). Statuses: `wrong_password` -> back to the lock panel; `too_many_attempts` -> "Too many attempts. Try again in Ns."; network error -> inline error; success with 0 rows still downloads a header-only file and says "No scores to export yet." The button is disabled while running.
- Pure helper in `logic.js`: `buildResultsCsv(rows: {name: string, team: number, scores: (number|null)[]}[]): string`. Header exactly `name,team,team1_score,team2_score,team3_score,team4_score,team5_score,team6_score`; `\r\n` line endings; one row per input row in the given order; `null` -> empty cell; RFC 4180 quoting for fields containing comma, quote, CR or LF (double the quotes); **spreadsheet formula-injection guard**: a name whose first character is `=`, `+`, `-`, `@`, tab or CR gets a leading `'` before quoting (names are user-controlled and the file will be opened in Excel); output starts with a UTF-8 BOM (`﻿`) so Excel reads accents correctly. Unit tests first (RED then GREEN): header; blank own-team cell; nulls; comma/quote/newline in names; `=cmd|' /C calc'!A0` and `+1`, `-1`, `@x` names get the `'` guard; a normal name with a leading space is unchanged; BOM present once at the start; empty input -> header only; scores array shorter/longer than 6 are padded/truncated to 6.
- Stub-harness checks: the button downloads exactly the expected file name and bytes for a sample (verify via a Blob/URL.createObjectURL spy or the harness's download handling); statuses handled as above; own-team cell blank in the file; no password in the file or URL.
- README: document the export (columns, own-team blank, spreadsheet-safe names, where the button is).
