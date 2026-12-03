# Team Judging Site Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A static GitHub Pages site where ~30 judges score 6 teams 0-4 and a live leaderboard shows the combined results, stored in Supabase.

**Architecture:** Static page (`index.html` + `logic.js` + `config.js`) calling Supabase through `supabase-js`. The table `scores` is locked down with RLS (no policies). All access goes through `security definer` functions and views, so validation and the own-team exclusion live in the database. The page polls the leaderboard every 5 s.

**Tech Stack:** HTML/CSS/vanilla JS (ES modules), `@supabase/supabase-js@2` via CDN, Postgres SQL, `node:test` for the pure-logic unit tests.

**Spec:** `docs/superpowers/specs/2026-12-03-team-judging-design.md`

## Global Constraints

- Teams: integers 1-6. Ratings: integers 0-4. Judge team: 1-6.
- No build step and no framework. The site must work when served as static files from GitHub Pages.
- Dark theme with an orange accent, matching the screenshot. Copy: title "Team Judging"; tabs "Score" and "Leaderboard"; scale labels "Weak" / "Exceptional"; header "Team N of 6"; indicator "Live · N judges scoring".
- Judge identity key = `lower(trim(name))`. Re-scoring updates the existing row.
- Leaderboard excludes rows where `judge_team = team`.
- Only the Supabase anon key appears in the page. No secrets in the repo.
- Deviation from spec: **polling (5 s) instead of Supabase realtime**, because realtime would require exposing table reads. The own-scores reload uses an RPC instead of table reads.
- Folder is not a git repo. Commit steps apply only if the user runs `git init`. Otherwise skip them.

## Review Focus

- Name with extra spaces or different case ("  Jeevan " vs "jeevan") counts as the same judge. Test in Task 1 (`normalizeName`).
- Empty or whitespace-only name, or no team chosen: cannot submit or score. Test in Task 1 (`canScore`).
- A rating outside 0-4 or a non-integer sent straight to the API is rejected by the database. Check in Task 2.
- A team with no counted scores (including a team only scored by its own members) appears on the leaderboard with "no scores yet" and does not break the ranking. Test in Task 1 (`rankTeams`).
- Network failure while saving: the page shows an error and keeps the selected rating so the judge can retry. Check in Task 3.

---

### Task 1: Pure logic (`logic.js`) with unit tests

**Files:**
- Create: `logic.js`
- Test: `tests/logic.test.js`

**Interfaces:**
- Produces (all named exports, ES module):
  - `normalizeName(name: string): string` — trim, collapse inner whitespace, lowercase.
  - `canScore(name: string, judgeTeam: number | null): boolean` — true only for a non-empty normalized name and an integer team in 1-6.
  - `rankTeams(rows: {team:number, avg_rating:number, judge_count:number}[]): {team:number, avg:number|null, judges:number, rank:number|null}[]` — always 6 entries (teams 1-6). Missing teams get `avg: null, judges: 0, rank: null`. Ranked by `avg` descending. Tied averages share a rank (competition ranking: 1, 1, 3). Unranked teams come last in team order.
  - `scoredCount(myScores: Record<number, number>): number` — how many of the 6 teams have a rating.

- [ ] **Step 1: Write the failing tests** in `tests/logic.test.js` using `node:test` and `node:assert/strict`, covering:
  - `normalizeName("  Jeevan  ")` and `normalizeName("JEEVAN")` both equal `"jeevan"`; `normalizeName("Ana   Maria")` equals `"ana maria"`.
  - `canScore("", 1)`, `canScore("   ", 1)`, `canScore("Jo", null)`, `canScore("Jo", 0)`, `canScore("Jo", 7)` are false; `canScore("Jo", 6)` is true.
  - `rankTeams([])` returns 6 entries, all `avg: null, rank: null`.
  - `rankTeams` with teams 2 and 5 at avg 3.5 and team 1 at 2 gives ranks 1, 1, 3 for teams 2, 5, 1, and teams 3, 4, 6 unranked and last.
  - `scoredCount({1:4, 3:0})` equals 2 (a rating of 0 counts as scored).
- [ ] **Step 2: Run** `node --test tests/` — Expected: FAIL (module not found).
- [ ] **Step 3: Implement** the four functions in `logic.js` to satisfy the interfaces above.
- [ ] **Step 4: Run** `node --test tests/` — Expected: all PASS.
- [ ] **Step 5: Commit** (if git): `feat: add judging logic`

### Task 2: Supabase schema (`supabase/schema.sql`)

**Files:**
- Create: `supabase/schema.sql`
- Create: `supabase/checks.sql` (manual verification queries)

**Interfaces:**
- Produces (Postgres, schema `public`):
  - Table `scores(judge_key text, judge_name text, judge_team int, team int, rating int, updated_at timestamptz)` with primary key `(judge_key, team)` and CHECKs: `judge_team between 1 and 6`, `team between 1 and 6`, `rating between 0 and 4`. RLS enabled with **no policies**. All table privileges revoked from `anon`/`authenticated`.
  - `submit_score(p_name text, p_judge_team int, p_team int, p_rating int) returns void` — `security definer`; rejects an empty name; upserts on `(judge_key, team)`, updating `judge_name`, `judge_team`, `rating`, `updated_at`. Also updates `judge_team` on all of that judge's rows. Executable by `anon`.
  - `my_scores(p_name text) returns table(team int, rating int, judge_team int)` — `security definer`; rows for that normalized name. Executable by `anon`.
  - View `leaderboard(team int, avg_rating numeric, judge_count int)` — counts only rows where `judge_team <> team`. Selectable by `anon`.
  - View `judge_stats(judge_count int)` — number of distinct `judge_key`. Selectable by `anon`.

- [ ] **Step 1: Write `supabase/schema.sql`** implementing the interfaces above. It must be safe to re-run (`create table if not exists`, `create or replace`). Set `search_path = public` on the security definer functions.
- [ ] **Step 2: Write `supabase/checks.sql`** with the statements and expected results as comments:
  - `select submit_score('Test One', 1, 2, 4);` then `select submit_score(' test  one', 1, 2, 3);` — `scores` has **one** row for that judge/team with rating 3.
  - `select submit_score('Test One', 1, 1, 4);` (own team) — row saved, but `leaderboard` shows no entry for team 1.
  - `select submit_score('Test One', 1, 2, 5);` — errors (rating check).
  - `select submit_score('   ', 1, 2, 2);` — errors (empty name).
  - `select * from my_scores('TEST ONE');` — returns the two rows.
  - Cleanup: `delete from scores where judge_key = 'test one';`
- [ ] **Step 3: Run** both files in the Supabase SQL editor and confirm every expected result. Report any mismatch.
- [ ] **Step 4: Confirm lockdown** by running, with the anon key via the REST URL, `GET /rest/v1/scores` and expecting a permission error or empty result, not data.
- [ ] **Step 5: Commit** (if git): `feat: add supabase schema`

### Task 3: The page (`index.html`, `config.js`)

**Files:**
- Create: `index.html` (markup, CSS, and an inline `<script type="module">`)
- Create: `config.js` exporting `SUPABASE_URL` and `SUPABASE_ANON_KEY` (placeholders to fill in)

**Interfaces:**
- Consumes: `normalizeName`, `canScore`, `rankTeams`, `scoredCount` from `logic.js`; RPCs `submit_score`, `my_scores`; views `leaderboard`, `judge_stats`.
- Behavior to implement:
  - **Header:** title, subtitle ("Rate each team 0-4 overall. Think about AI Innovation, Impact and Story. Results from all judges combine on the leaderboard."), Score / Leaderboard tabs, "Your name" input, team picker 1-6 ("Your team"), and the live indicator.
  - **Gate:** until `canScore(name, team)` is true, the Score tab shows a message asking for name and team and the rating buttons are disabled.
  - **Score tab:** "Team N of 6" with prev/next arrows (top and bottom, as in the screenshot) and 6 dots. The dots are filled for teams already rated. The card shows the team number and name, an "N / 6 scored" pill, one question line naming AI Innovation, Impact and Story, and rating buttons 0-4 with "Weak" and "Exceptional" labels. Clicking a rating calls `submit_score` right away and shows the selected state and a brief "Saved". Your own team's card carries a note: "Your own team: saved but not counted on the leaderboard."
  - **Leaderboard tab:** a rank, team, average (1 decimal), and judge count for each of the 6 teams from `rankTeams`; "no scores yet" for unranked teams. Refreshes every 5 s while the tab is open; the live indicator reads `judge_stats`.
  - **Persistence:** name and team stored in `localStorage`. On load, if both exist, call `my_scores` to restore the judge's ratings.
  - **Errors:** a failed save shows an inline error, keeps the selected rating in the UI as unsaved, and lets the judge click again to retry.
  - Responsive down to 375 px width.

- [ ] **Step 1: Write the page** to the behavior above, matching the screenshot's look (dark background, orange accent for the active tab and dot, rounded cards).
- [ ] **Step 2: Fill in `config.js`** with the user's project URL and anon key (ask the user for them; do not guess).
- [ ] **Step 3: Serve locally** with `python3 -m http.server 8000` from the project folder, open it in a browser (Chrome DevTools MCP is available), and walk through: enter name and team, rate all 6 teams, reload and confirm ratings are restored, open Leaderboard and confirm the own-team score is excluded.
- [ ] **Step 4: Check the Review Focus items:** a name with odd spacing and case maps to the same judge; the blank name gate; a simulated network failure (DevTools offline) shows an error and a retry works; a team with no counted scores shows "no scores yet".
- [ ] **Step 5: Screenshot** the Score tab and the Leaderboard tab at desktop and 375 px width and compare them with the supplied screenshot.
- [ ] **Step 6: Commit** (if git): `feat: add judging page`

### Task 4: Setup and deploy notes (`README.md`)

**Files:**
- Create: `README.md`

- [ ] **Step 1: Write the README** with, in order: create a Supabase project; paste `supabase/schema.sql` into the SQL editor; copy the project URL and anon key into `config.js`; push to a GitHub repo; Settings → Pages → deploy from branch `main` / root; share the URL; export results afterward (`select * from leaderboard;`). Note that the anon key is meant to be public and that the database rules, not the key, protect the data. Note the limits (a judge can pose as another name, and a free Supabase project pauses after about a week idle).
- [ ] **Step 2: Follow the README yourself**, using only what it says, up to the local test, and fix anything unclear.
- [ ] **Step 3: Commit** (if git): `docs: add setup instructions`
