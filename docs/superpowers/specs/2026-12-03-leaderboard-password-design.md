# Leaderboard password: short design

Addendum to `2026-12-03-team-judging-design.md`. That spec said the leaderboard is visible to everyone; this changes it.

## Intent
Only certain people (the organizers) should see the results. Judges still score as before. The repo is public, so the password cannot be in the code, the docs or the git history.

## Goals
- The Leaderboard tab asks for a password. With the right one it shows the live leaderboard exactly as today.
- The check happens **in the database**. The page cannot be bypassed, because the leaderboard view stops being readable with the public anon key.
- The password is not in the repo. Only a salted bcrypt hash exists, stored in the database.
- The password can be changed at any time without a code change.

## Non-goals / anti-goals
- No per-person accounts and no audit of who looked (the user chose a single shared password).
- Not protection against a determined attacker with unlimited guesses. It stops casual access. See limits below.
- Score tab and judging flow are unchanged.

## Decisions (user)
- One shared password; value supplied by the user in chat. It is applied directly to the database by the controller and is never written to any file or commit.

## Decisions (my calls, open to correction)
- **Storage:** table `app_settings(key text primary key, value text)`, RLS on, no access for anon/authenticated. Row `leaderboard_password_hash` holds `crypt(password, gen_salt('bf'))` (pgcrypto, bcrypt).
- **Check:** new RPC `get_leaderboard(p_password text) returns table(team int, avg_rating numeric, judge_count int)`, `security definer`, `search_path` pinned. A wrong, empty or null password raises `wrong password` and returns nothing. It uses the same aggregation as today's `leaderboard` view.
- **Lockdown:** `select` on the `leaderboard` view is revoked from `anon` and `authenticated`. `judge_stats` stays public, so "Live · N judges scoring" still shows for everyone (it exposes a count only).
- **Changing the password:** owner-only function `set_leaderboard_password(p_password text)` (not executable by anon). Run it in the Supabase SQL editor with the new password. It rejects passwords shorter than 8 characters. `schema.sql` creates the function and an empty settings table but never contains a password.
- **Page:** on the Leaderboard tab, if there is no accepted password, show a lock panel (password field and "Show leaderboard"). A wrong password shows an inline error. A right one is remembered in `localStorage` on that device, and polling continues every 5 s using it. A "Lock" button forgets it. If the stored password is rejected later (rotated), the tab goes back to the lock panel. Judges who never enter it see only the lock panel.
- **Rollout:** apply the SQL to the live project, set the password from the controller's shell without writing it to disk, push to `main` so Pages redeploys. README documents how to change the password.

## Limits to tell the user
- Anyone can guess passwords through the public API. bcrypt makes each guess slow, but there is no lockout. Use a long password if the results are sensitive. It can be changed any time with `set_leaderboard_password`.
- The password is stored in plain text in `localStorage` on each organizer's device.
- Anyone who learns the password sees everything. Change it via `set_leaderboard_password`, and every device will be sent back to the prompt.
- The password was typed into the Claude chat, so it exists in the user's session transcript.

## Approaches considered
1. **Shared password checked in the database (chosen).** No new service, and the protection cannot be bypassed from the browser.
2. **Supabase Auth with an email allowlist.** Per-person access and revocation, but needs email sign-in setup and adds failure points on the day.
3. **Secret link.** Weakest: whoever has the link has the results, and the link is visible in the URL.

## Verification (what a builder must prove)
- Local Postgres (same method as before): wrong, empty and null passwords raise `wrong password`; the right one returns the same rows as the old view, including own-team exclusion; as `anon`, `select * from leaderboard` and `select * from app_settings` are permission-denied; `set_leaderboard_password` is not callable by anon and rejects short passwords; `schema.sql` is idempotent; running it again never overwrites an existing hash.
- Page, using the stub harness: lock panel on first visit; wrong password error and retry; right password shows the board and survives reload; Lock forgets it; rotated password sends the tab back to the lock panel; blocked localStorage still works for the session.
- Real project, by the controller: after applying, direct `GET /rest/v1/leaderboard` with the anon key is denied; `get_leaderboard` with a wrong password fails; with the right password succeeds; test rows cleaned up.
- No tracked file contains the password (grep before pushing).

## Left to the builder
Lock-panel styling (match the existing dark theme), exact wording of messages, README wording.

## Addendum: user requests added during the build
- **Remove the judge-facing own-team note** on the Score tab. Judges are not told that their own team's score is excluded. The exclusion stays in the database. The Leaderboard-tab line for organizers stays.
- **Submit button + confetti.** When the judge has finished scoring — all six teams saved, or all five teams other than their own — a "Submit my scores" button appears. Scores already autosave, so it only reassures judges. Pressing it shows a thank-you message and drops confetti from the top of the screen (about 3 s, no library, honours `prefers-reduced-motion`). My calls: the button appears only when the required ratings are server-confirmed so the message is truthful; it makes no server call.
