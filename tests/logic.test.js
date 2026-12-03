import { test } from "node:test";
import assert from "node:assert/strict";
import { normalizeName, canScore, rankTeams, scoredCount } from "../logic.js";

test("normalizeName trims, collapses whitespace and lowercases", () => {
  assert.equal(normalizeName("  Jeevan  "), "jeevan");
  assert.equal(normalizeName("JEEVAN"), "jeevan");
  assert.equal(normalizeName("Ana   Maria"), "ana maria");
});

test("normalizeName treats non-string input as empty", () => {
  assert.equal(normalizeName(null), "");
  assert.equal(normalizeName(undefined), "");
});

test("canScore requires a name and an integer team 1-6", () => {
  assert.equal(canScore("", 1), false);
  assert.equal(canScore("   ", 1), false);
  assert.equal(canScore("Jo", null), false);
  assert.equal(canScore("Jo", 0), false);
  assert.equal(canScore("Jo", 7), false);
  assert.equal(canScore("Jo", 6), true);
});

test("rankTeams with no rows returns 6 unranked teams", () => {
  const out = rankTeams([]);
  assert.equal(out.length, 6);
  out.forEach((r, i) => {
    assert.deepEqual(r, { team: i + 1, avg: null, judges: 0, rank: null });
  });
});

test("rankTeams uses competition ranking for ties, unranked last", () => {
  const out = rankTeams([
    { team: 1, avg_rating: 2, judge_count: 4 },
    { team: 2, avg_rating: 3.5, judge_count: 6 },
    { team: 5, avg_rating: 3.5, judge_count: 2 },
  ]);
  assert.deepEqual(out.map((r) => r.team), [2, 5, 1, 3, 4, 6]);
  assert.deepEqual(out.map((r) => r.rank), [1, 1, 3, null, null, null]);
  assert.equal(out[0].judges, 6);
  assert.equal(out[2].avg, 2);
});

test("rankTeams coerces numeric-string averages", () => {
  const out = rankTeams([
    { team: 3, avg_rating: "3.5000", judge_count: "2" },
    { team: 4, avg_rating: "1.0", judge_count: 1 },
  ]);
  assert.equal(out[0].team, 3);
  assert.equal(out[0].avg, 3.5);
  assert.equal(out[0].judges, 2);
  assert.equal(out[1].rank, 2);
});

test("scoredCount counts rated teams, including a 0 rating", () => {
  assert.equal(scoredCount({}), 0);
  assert.equal(scoredCount({ 1: 4, 3: 0 }), 2);
});
