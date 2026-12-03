# Team Judging

A static page where about 30 judges score 6 teams from 0 to 4. Scores are stored in Supabase and combine on a live leaderboard. It is hosted on GitHub Pages. There is no build step.

## Quick start

The Supabase project already exists, the schema is already applied, and `config.js` already holds that project's public URL and anon key. To go live you only need to publish the repo:

1. Create the repo `team-judging` in the GitHub org `Volaris-AIAccelerators` (public) and push the `main` branch. The site's code lives on `main`, and that is the branch Pages publishes.
2. In the repo, go to Settings > Pages. Set Source to "Deploy from a branch", branch `main`, folder `/ (root)`.
3. Wait for the Pages deploy to finish, then open `https://volaris-aiaccelerators.github.io/team-judging/` and share it with the judges.
4. Before the event, open the page, score a team, and check that it appears on the Leaderboard tab. Then clear the test data (see "Reset scores").

The org must allow public repos and GitHub Pages. The GitHub repo and the Supabase project are separate things: `config.js` must be pushed with the real public URL and anon key, or the live page cannot reach the database.

If the page reports a connection problem or scores do not save, the free Supabase project may have paused (see "Limits").

## How it works

- A judge enters a name and their own team (1-6), then rates each of the 6 teams from 0 to 4 as one overall rating. The prompt says to think about AI Innovation, Impact and Story.
- A judge can score their own team. That score is saved but left out of the leaderboard.
- Scoring a team again updates the earlier score. A judge is identified by name (trimmed, case-insensitive), so the same name on another device continues the same scores.
- The leaderboard shows average rating, number of judges and rank per team. It refreshes every 5 seconds while the Leaderboard tab is showing and the browser tab is visible. The Score tab only refreshes the judge count, every 15 seconds.
- There are no logins. A judge could type someone else's name and overwrite their scores. This is accepted for a room of about 30 people.

## Results after the event

Open the Supabase dashboard, go to SQL Editor, and run:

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

The SQL editor runs as the project owner, so it can read the `scores` table. The browser cannot.

## Reset scores

Between rounds or after test runs, in the SQL Editor:

```sql
delete from scores;
```

This removes every score and cannot be undone. Export first if you need the data.

To remove one judge (for example a test entry or a misspelt duplicate), delete their rows by the stored key. The key is their name trimmed, with inner spaces collapsed, in lowercase:

```sql
delete from scores where judge_key = 'their name lowercased';
```

To spot bogus judges, look through the per-score query under "Results after the event" for unexpected names, then delete them as above.

## Set up a new Supabase project from scratch

Only needed if you are not using the existing project.

1. Create a project at https://supabase.com/dashboard.
2. Open SQL Editor, paste the whole of `supabase/schema.sql`, and run it. It is safe to re-run.
3. Optional: run the statements in `supabase/checks.sql` one at a time and compare each result with its "Expected" comment. Cases marked "ERROR" in the comments show errors in the SQL editor on purpose. The cleanup statements at the end delete the test rows.
4. In Project Settings > API, copy the Project URL and the anon (public) key into `config.js` as `SUPABASE_URL` and `SUPABASE_ANON_KEY`. Newer dashboards may label the key "Publishable" or "Legacy anon"; use that public one, never `service_role`.
5. Commit and push `config.js`.

Never put the `service_role` key or the database password in this repo.

## Why the anon key is public

`config.js` is served to every visitor, so the anon key is visible to anyone. That is intended. The database rules protect the data, not the key. Row-level security is on for `scores` with no table policies, and the browser role has no access to the table. Through the anon key the browser can only:

- call `submit_score` (save a rating) and `my_scores` (reload that judge's own ratings), both security definer functions;
- read the `leaderboard` and `judge_stats` views.

Supabase's Security Advisor will flag the `leaderboard` and `judge_stats` views as "security definer views", and the `scores` table as "RLS enabled, no policies". Both are intentional. This is the lockdown by design: the browser reads only the aggregate views and never touches the table.

Ratings outside 0-4, teams outside 1-6, empty names and names longer than 80 characters are rejected by the database. The own-team exclusion lives only in the database (`leaderboard` skips rows where `judge_team = team`), not in the page or `logic.js`.

## Run locally

```sh
python3 -m http.server 8000
```

Then open http://localhost:8000. It talks to the Supabase project in `config.js`, so scores entered locally are real scores (use "Reset scores" afterward). Use a server rather than opening `index.html` as a file, because the page loads `config.js` and `logic.js` as ES modules.

Unit tests (name handling, ranking; needs Node.js, no install step):

```sh
node --test tests/
```

## Files

- `index.html`: the whole page (CSS and JS inline).
- `logic.js`: name normalisation, score-gating (`canScore`), ranking and progress count, shared with the tests in `tests/`.
- `config.js`: Supabase URL and anon key.
- `supabase/schema.sql`: table, functions, views and privileges.
- `supabase/checks.sql`: manual checks for the schema.
- `vendor/supabase.js`: supabase-js, pinned and served from this repo so the event does not depend on a CDN being reachable. Version and update steps are in `vendor/README.md`.

## Limits

- Free Supabase projects pause after about a week of inactivity. If the page cannot load or save scores, open the Supabase dashboard and restore the project, then reload. Do this the day before the event.
- Anyone can pose as another judge by typing their name.
