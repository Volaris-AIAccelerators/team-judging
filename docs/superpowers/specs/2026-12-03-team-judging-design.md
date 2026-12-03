# Team Judging site: short design

## Intent
About 30 people at the Barca Accelerator score 6 teams during the event. Results combine on a live leaderboard. The site is hosted free on GitHub Pages, with Supabase storing the scores.

## Goals
- Look and feel match the supplied screenshot: dark theme, orange accent, Score and Leaderboard tabs, "Team N of 6" stepper with prev/next arrows and dots, "Live · N judges scoring" indicator.
- Judge enters **name** and **their team (1-6)** once.
- Judge gives each of the 6 teams **one overall rating, 0-4**, with a prompt to think about **AI Innovation, Impact and Story** (the three criteria are named in the prompt, not scored separately).
- Scores save to Supabase. The leaderboard shows average score, number of judges, and rank per team.

## Non-goals / anti-goals
- No logins and no admin dashboard.
- Not meant to resist a determined cheater. Anyone can type a different name or claim a different team. This is acceptable for 30 people in a room.
- No build step, no framework.

## Decisions (user)
- Judges **can score their own team**, but those scores are **excluded from the leaderboard**.

## Decisions (my calls, open to correction)
- **Stack:** one `index.html` with inline CSS and JS, plus `@supabase/supabase-js` from a CDN. Deploys to GitHub Pages as is.
- **Scale:** 0-4 with "Weak" and "Exceptional" labels at the ends, as in the screenshot.
- **Identity:** a judge is identified by name (trimmed, case-insensitive). Re-scoring updates earlier scores instead of adding new rows.
- **Leaderboard:** visible to everyone and updates live while voting is open (Supabase realtime, with a polling fallback).
- **Progress:** each team page shows "scored / not scored", and the stepper dots show which teams are done.
- **Returning judges:** name and team are remembered in localStorage and the judge's own earlier scores are reloaded.

## Data model
Table `scores`:
- `judge_name` text (stored lowercased for the unique key; display name kept separately)
- `judge_team` int, 1-6
- `team` int, 1-6 (the team being scored)
- `rating` int, 0-4 (check constraint)
- `updated_at` timestamptz
- unique on `(judge_name_key, team)`

A view `leaderboard` aggregates `avg(rating)` and `count(*)` per team, **where `judge_team <> team`**. That rule lives in the database, not the page.

Row-level security with the public anon key: allow insert and update on `scores`; allow select on the `leaderboard` view. No deletes. Results can only be read as aggregates, so individual scores are not exposed through the page.

## Approaches considered
1. **Single static page + Supabase (chosen).** The simplest option and the best fit for GitHub Pages.
2. **Framework (React/Vite) with a GitHub Actions deploy.** More tooling and nothing gained for one screen.
3. **Google Sheets + Apps Script as the backend.** Less setup, but the 0-4 limits and the own-team exclusion are harder to enforce, and live updates are clunkier.

## Left to the builder
- Exact visual details (spacing, animations, mobile layout), keeping the look of the screenshot.
- Supabase setup steps, written down so the user can paste the SQL into the dashboard and add the project URL and anon key to the page.
- Error handling: network failure on save, and a "Saved" confirmation.
