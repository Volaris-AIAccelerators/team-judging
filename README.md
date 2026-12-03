# Team Judging

A static page where about 30 judges score 6 teams from 0 to 4. Scores are stored in Supabase and combine on a live leaderboard that only organizers can open, on the password-protected Admin tab. It is hosted on GitHub Pages. There is no build step.

## Quick start

The Supabase project already exists, the schema is already applied, and `config.js` already holds that project's public URL and anon key. To go live you only need to publish the repo:

1. Create the repo `team-judging` in the GitHub org `Volaris-AIAccelerators` (public) and push the `main` branch. The site's code lives on `main`, and that is the branch Pages publishes.
2. In the repo, go to Settings > Pages. Set Source to "Deploy from a branch", branch `main`, folder `/ (root)`.
3. Wait for the Pages deploy to finish, then open `https://volaris-aiaccelerators.github.io/team-judging/` and share it with the judges.
4. Before the event, open the page, score a team, unlock the Admin tab and check that the score appears on the leaderboard. Then press "Clear all scores" (see "Reset scores").

### Deploying

Push to `main`, then wait for the Pages build to finish. GitHub Pages caches files for about 10 minutes, so deploy at least 15 minutes before judges open the page. `index.html` imports `logic.js?v=2` and `config.js?v=2`; bump the `?v=` number in `index.html` whenever those files change in a way the page depends on. Clear test data ("Clear all scores") before sharing the link.

The org must allow public repos and GitHub Pages. The GitHub repo and the Supabase project are separate things: `config.js` must be pushed with the real public URL and anon key, or the live page cannot reach the database.

If the page reports a connection problem or scores do not save, the free Supabase project may have paused (see "Limits").

## How it works

- A judge enters a name and their own team (1-6), then rates each of the 6 teams from 0 to 4 as one overall rating. The prompt says to think about AI Innovation, Impact and Story.
- A judge can score their own team. That score is saved but left out of the leaderboard. The Score tab does not show this rule; the Admin panel states it.
- When a judge has a saved rating for every team (or for every team except their own), a "Submit my scores" button appears below the team card. Scores already save automatically, so the button makes no server call; it shows "Thanks, your scores are submitted." and drops confetti for about 3 seconds (just the message if the device asks for reduced motion). The message clears when a rating or the judge's team changes.
- Scoring a team again updates the earlier score. A judge is identified by name (trimmed, case-insensitive), so the same name on another device continues the same scores.
- A judge's open page re-reads their saved ratings when it comes back into view, on window focus and every 30 seconds on the Score tab, so changes from another device or from "Clear all scores" show up without a reload.
- The leaderboard (on the Admin tab, once unlocked) shows average rating, number of judges and rank per team. It refreshes every 5 seconds while the Admin tab is showing and the browser tab is visible. Otherwise the page only refreshes the judge count ("Live · N judges scoring"), every 15 seconds.
- There are no logins. A judge could type someone else's name and overwrite their scores. This is accepted for a room of about 30 people.

## Admin tab

The Admin tab holds the leaderboard and the organizer tools. It is locked with one shared password. The password is checked in the database (only a bcrypt hash is stored there, in the `app_settings` table). The real password is not in this repo, its history or `config.js`, and must never be added.

- **Unlocking.** Enter the password and press Unlock (or Enter). After every attempt the Unlock button waits 3 seconds and shows a countdown. The database enforces the same limit for everyone: after a wrong password, any attempt in the next 3 seconds is refused with "Too many attempts. Try again in Ns.", even with the right password.
- An accepted password is kept in that browser's `localStorage` (in memory only if storage is blocked), so the tab stays unlocked after a reload. **Lock** forgets it on that device. If the password is changed, a device that was unlocked goes back to the lock panel with "The password changed. Enter the new one." the next time it refreshes the leaderboard or uses an admin button while the Admin tab is open.
- Judges who don't have the password see only the lock panel.
- **Export results** downloads `team-judging-results-YYYY-MM-DD.csv` (today's date). One row per judge, columns `name,team,team1_score,...,team6_score`. The judge's own-team score is left blank (it doesn't count), as are teams they didn't score. Names that a spreadsheet would treat as a formula (starting with `=`, `+`, `-`, `@`, a tab or a carriage return) get a leading `'`, so the file is safe to open in Excel or Google Sheets. The file is UTF-8 so accents show correctly.
- **Clear all scores** asks "Clear all scores?" in a confirmation window, then deletes every judge's scores. **This cannot be undone**; export first if you need the data. Judges who already have the page open see their ratings disappear when the page comes back into view or gets focus, or within about 30 seconds on the Score tab; until then they still see the old ratings, and a rating they press is saved as a new score.

### Change the admin password

In the Supabase dashboard, SQL Editor, run (at least 8 characters; spaces around it are ignored):

```sql
select set_leaderboard_password('your-new-password');
```

Then clear that query from the SQL editor history, because it contains the password in plain text. A device that was unlocked with the old password goes back to the lock panel on its next leaderboard refresh or admin action while its Admin tab is open.

### Limits of the password

- It is one shared password, with no per-person accounts. Anyone who learns it sees everything and can clear the scores.
- Guessing is slowed (one attempt every 3 seconds, globally) but there is no lockout. Use a long password.
- Because the 3-second limit is shared, someone sending a wrong guess about every 3 seconds (for example with a script) can keep organizers locked out for as long as they keep going. If you are locked out, use the SQL editor queries under "Results after the event", and change the password with `set_leaderboard_password`.
- The password sits in plain text in `localStorage` on each organizer device that unlocked the tab. Press Lock on shared devices.

## Results after the event

The easiest way is **Export results** on the Admin tab (see above). From the SQL editor instead:

In the Supabase dashboard, SQL Editor, run:

```sql
select * from leaderboard order by avg_rating desc;
```

Teams with no counted scores (none yet, or only from their own judges) are absent from the view.

For every individual score:

```sql
select judge_name, judge_team, team, rating, updated_at
from scores
order by judge_name, team;
```

The SQL editor runs as the project owner, so it can read the `leaderboard` view and the `scores` table. The browser cannot.

## Reset scores

Between rounds or after test runs, use **Clear all scores** on the Admin tab, or in the SQL Editor:

```sql
delete from scores;
```

Either way this removes every score and cannot be undone. Export first if you need the data.

To remove one judge (for example a test entry or a misspelt duplicate), delete their rows by the stored key. The key is their name trimmed, with inner spaces collapsed, in lowercase:

```sql
delete from scores where judge_key = 'their name lowercased';
```

To spot bogus judges, look through the per-score query under "Results after the event" for unexpected names, then delete them as above.

## Set up a new Supabase project from scratch

Only needed if you are not using the existing project.

1. Create a project at https://supabase.com/dashboard.
2. Open SQL Editor, paste the whole of `supabase/schema.sql`, and run it. It is safe to re-run.
3. Set the admin password (see "Change the admin password"). Until it is set, the Admin tab rejects every password.
4. Optional, **on a local or scratch database only**: run the statements in `supabase/checks.sql` one at a time and compare each result with its "Expected" comment. Cases marked "ERROR" in the comments show errors on purpose. **Never run `checks.sql` on the live project**: it sets and then deletes the admin password and writes test scores.
5. In Project Settings > API, copy the Project URL and the anon (public) key into `config.js` as `SUPABASE_URL` and `SUPABASE_ANON_KEY`. Newer dashboards may label the key "Publishable" or "Legacy anon"; use that public one, never `service_role`.
6. Commit and push `config.js`.

If `schema.sql` fails with `function extensions.crypt does not exist`, the pgcrypto extension is installed in a different schema. In the dashboard under Database > Extensions, disable pgcrypto and enable it again in schema `extensions`, then re-run `schema.sql`.

Never put the `service_role` key or the database password in this repo.

## Why the anon key is public

`config.js` is served to every visitor, so the anon key is visible to anyone. That is intended. The database rules protect the data, not the key. Row-level security is on for `scores` with no table policies, and the browser role has no access to the table. Through the anon key the browser can only:

- call `submit_score` (save a rating) and `my_scores` (reload that judge's own ratings), both security definer functions;
- call the admin functions `get_leaderboard`, `export_scores` and `clear_all_scores`, which do nothing without the admin password;
- read the `judge_stats` view (the judge count only).

The `leaderboard` view and the `app_settings` table are not readable with the anon key. Supabase's Security Advisor will flag the views as "security definer views", and the `scores` table as "RLS enabled, no policies". Both are intentional: the browser never touches the table directly.

Ratings outside 0-4, teams outside 1-6, empty names and names longer than 80 characters are rejected by the database. The own-team exclusion lives only in the database (`leaderboard` skips rows where `judge_team = team`), not in the page or `logic.js`.

## Run locally

```sh
python3 -m http.server 8000
```

Then open http://localhost:8000. It talks to the Supabase project in `config.js`, so scores entered locally are real scores, and Clear all scores clears the real data (use "Reset scores" afterward). Use a server rather than opening `index.html` as a file, because the page loads `config.js` and `logic.js` as ES modules.

Unit tests (name handling, ranking, the Submit check, the CSV export; needs Node.js, no install step):

```sh
node --test tests/
```

## Files

- `index.html`: the whole page (CSS and JS inline).
- `logic.js`: name normalisation, score-gating (`canScore`), ranking, progress count, the finished-scoring check (`canSubmit`) and the CSV builder (`buildResultsCsv`), shared with the tests in `tests/`.
- `config.js`: Supabase URL and anon key.
- `supabase/schema.sql`: table, functions, views and privileges.
- `supabase/checks.sql`: manual checks for the schema. Local or scratch database only, never the live project.
- `vendor/supabase.js`: supabase-js, pinned and served from this repo so the event does not depend on a CDN being reachable. Version and update steps are in `vendor/README.md`.

## Limits

- Free Supabase projects pause after about a week of inactivity. If the page cannot load or save scores, open the Supabase dashboard and restore the project, then reload. Do this the day before the event.
- Anyone can pose as another judge by typing their name.
