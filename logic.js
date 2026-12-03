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
