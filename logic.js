const TEAM_COUNT = 6;

export function normalizeName(name) {
  if (typeof name !== "string") return "";
  return name.trim().replace(/\s+/g, " ").toLowerCase();
}

export function canScore(name, judgeTeam) {
  return (
    normalizeName(name) !== "" &&
    Number.isInteger(judgeTeam) &&
    judgeTeam >= 1 &&
    judgeTeam <= TEAM_COUNT
  );
}

export function rankTeams(rows) {
  const byTeam = new Map();
  for (const row of rows || []) {
    const avg = Number(row.avg_rating);
    if (row.avg_rating == null || Number.isNaN(avg)) continue;
    byTeam.set(Number(row.team), { avg, judges: Number(row.judge_count) || 0 });
  }

  const ranked = [];
  const unranked = [];
  for (let team = 1; team <= TEAM_COUNT; team++) {
    const found = byTeam.get(team);
    if (found) ranked.push({ team, avg: found.avg, judges: found.judges, rank: null });
    else unranked.push({ team, avg: null, judges: 0, rank: null });
  }

  ranked.sort((a, b) => b.avg - a.avg || a.team - b.team);
  ranked.forEach((entry, i) => {
    entry.rank = i > 0 && entry.avg === ranked[i - 1].avg ? ranked[i - 1].rank : i + 1;
  });

  return [...ranked, ...unranked];
}

export function scoredCount(myScores) {
  let count = 0;
  for (let team = 1; team <= TEAM_COUNT; team++) {
    const v = myScores?.[team];
    if (v !== undefined && v !== null) count++;
  }
  return count;
}

// Finished scoring: every team other than the judge's own has a saved 0-4
// rating. The judge's own team may or may not be rated.
export function canSubmit(saved, judgeTeam) {
  if (!Number.isInteger(judgeTeam) || judgeTeam < 1 || judgeTeam > TEAM_COUNT) return false;
  for (let team = 1; team <= TEAM_COUNT; team++) {
    if (team === judgeTeam) continue;
    const v = saved?.[team];
    if (!Number.isInteger(v) || v < 0 || v > 4) return false;
  }
  return true;
}

const CSV_HEADER = ["name", "team", "team1_score", "team2_score", "team3_score", "team4_score", "team5_score", "team6_score"];

function csvField(value) {
  const s = String(value);
  return /[",\r\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
}

// One row per judge: name, own team, then a score per team 1-6. A score is
// written only if it is an integer 0-4, so null (e.g. the judge's own team) is
// blank. Names are user-typed and the file is opened in spreadsheets, so a
// name that would start a formula gets a leading '.
// Starts with a UTF-8 BOM so Excel reads accents; CRLF line endings (RFC 4180).
export function buildResultsCsv(rows) {
  const lines = [CSV_HEADER.join(",")];
  for (const row of rows || []) {
    let name = typeof row?.name === "string" ? row.name : "";
    if (/^[=+\-@\t\r]/.test(name)) name = "'" + name;
    const team = Number.isInteger(row?.team) ? String(row.team) : "";
    const scores = [];
    for (let i = 0; i < TEAM_COUNT; i++) {
      const v = Array.isArray(row?.scores) ? row.scores[i] : null;
      scores.push(Number.isInteger(v) && v >= 0 && v <= 4 ? String(v) : "");
    }
    lines.push([csvField(name), team, ...scores].join(","));
  }
  return "\uFEFF" + lines.map((l) => l + "\r\n").join("");
}
