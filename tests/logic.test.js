import { test } from "node:test";
import assert from "node:assert/strict";
import { normalizeName, canScore, rankTeams, scoredCount, canSubmit, buildResultsCsv } from "../logic.js";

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

test("canSubmit is false without a valid judge team", () => {
  const all = { 1: 2, 2: 3, 3: 1, 4: 4, 5: 0, 6: 2 };
  assert.equal(canSubmit(all, null), false);
  assert.equal(canSubmit(all, 0), false);
  assert.equal(canSubmit(all, 7), false);
  assert.equal(canSubmit(all, 2.5), false);
  assert.equal(canSubmit(all, "3"), false);
});

test("canSubmit is true when the 5 other teams are saved, own team missing", () => {
  assert.equal(canSubmit({ 1: 2, 2: 3, 4: 4, 5: 1, 6: 2 }, 3), true);
});

test("canSubmit is true when all 6 teams are saved", () => {
  assert.equal(canSubmit({ 1: 2, 2: 3, 3: 4, 4: 4, 5: 1, 6: 2 }, 3), true);
});

test("canSubmit is false with only 4 other teams saved", () => {
  assert.equal(canSubmit({ 1: 2, 2: 3, 4: 4, 5: 1 }, 3), false);
  assert.equal(canSubmit({}, 3), false);
});

test("canSubmit counts a rating of 0 as saved", () => {
  assert.equal(canSubmit({ 1: 0, 2: 0, 4: 0, 5: 0, 6: 0 }, 3), true);
});

test("canSubmit is false when the own team is rated but another team is missing", () => {
  assert.equal(canSubmit({ 1: 2, 2: 3, 3: 4, 4: 4, 5: 1 }, 3), false);
});

test("canSubmit ignores out-of-range, NaN and non-integer ratings", () => {
  const base = { 1: 2, 2: 3, 4: 4, 5: 1 };
  for (const bad of [5, -1, NaN, 2.5, "2", null, undefined]) {
    assert.equal(canSubmit({ ...base, 6: bad }, 3), false, `rating ${String(bad)}`);
  }
});

const BOM = "\uFEFF";
const HEADER = "name,team,team1_score,team2_score,team3_score,team4_score,team5_score,team6_score";
const csvLines = (csv) => csv.slice(BOM.length).split("\r\n");

test("buildResultsCsv starts with one BOM and the exact header", () => {
  const csv = buildResultsCsv([]);
  assert.ok(csv.startsWith(BOM + HEADER + "\r\n"));
  assert.equal(csv.indexOf(BOM, 1), -1);
});

test("buildResultsCsv with no rows is header only", () => {
  assert.equal(buildResultsCsv([]), BOM + HEADER + "\r\n");
});

test("buildResultsCsv writes one CRLF row per judge, own team and nulls blank", () => {
  const csv = buildResultsCsv([
    { name: "Ana", team: 2, scores: [3, null, 4, 0, 2, 1] },
    { name: "Bo", team: 5, scores: [null, 1, null, null, null, null] },
  ]);
  assert.equal(csv, BOM + HEADER + "\r\n" + "Ana,2,3,,4,0,2,1\r\n" + "Bo,5,,1,,,,\r\n");
  assert.ok(!/[^\r]\n/.test(csv), "only CRLF line endings");
});

test("buildResultsCsv quotes commas, quotes and newlines (RFC 4180)", () => {
  const lines = csvLines(buildResultsCsv([
    { name: "Smith, Jo", team: 1, scores: [null, 1, 1, 1, 1, 1] },
    { name: 'Jo "JJ" Lee', team: 1, scores: [] },
  ]));
  assert.equal(lines[1], '"Smith, Jo",1,,1,1,1,1,1');
  assert.equal(lines[2], '"Jo ""JJ"" Lee",1,,,,,,');
  const nl = buildResultsCsv([{ name: "Two\nLines", team: 3, scores: [] }]);
  assert.ok(nl.includes('"Two\nLines",3,,,,,,\r\n'));
  const cr = buildResultsCsv([{ name: "A\rB", team: 3, scores: [] }]);
  assert.ok(cr.includes('"A\rB",3'));
});

test("buildResultsCsv guards names that a spreadsheet would run as formulas", () => {
  const names = ["=cmd|' /C calc'!A0", "+1", "-1", "@x", "\tTab", "\rCR"];
  const csv = buildResultsCsv(names.map((name) => ({ name, team: 1, scores: [] })));
  assert.ok(csv.includes("\r\n'=cmd|' /C calc'!A0,1,"));
  assert.ok(csv.includes("\r\n'+1,1,"));
  assert.ok(csv.includes("\r\n'-1,1,"));
  assert.ok(csv.includes("\r\n'@x,1,"));
  assert.ok(csv.includes("\r\n'\tTab,1,"));
  assert.ok(csv.includes('\r\n"\'\rCR",1,'));
  assert.ok(buildResultsCsv([{ name: "=1+2, x", team: 1, scores: [] }]).includes('\r\n"\'=1+2, x",1,'));
});

test("buildResultsCsv leaves a normal name with a leading space unchanged", () => {
  assert.equal(csvLines(buildResultsCsv([{ name: " Ana", team: 4, scores: [1, 1, 1, null, 1, 1] }]))[1], " Ana,4,1,1,1,,1,1");
});

test("buildResultsCsv pads short and truncates long score arrays to 6", () => {
  const lines = csvLines(buildResultsCsv([
    { name: "Short", team: 1, scores: [null, 2] },
    { name: "Long", team: 1, scores: [null, 1, 2, 3, 4, 0, 4, 4] },
    { name: "None", team: 1 },
  ]));
  assert.equal(lines[1], "Short,1,,2,,,,");
  assert.equal(lines[2], "Long,1,,1,2,3,4,0");
  assert.equal(lines[3], "None,1,,,,,,");
});

test("buildResultsCsv leaves out-of-range and non-integer scores blank", () => {
  const lines = csvLines(buildResultsCsv([
    { name: "Odd", team: 2, scores: [5, -1, 2.5, "3", NaN, 4] },
    { name: "NoTeam", team: null, scores: [1, 1, 1, 1, 1, 1] },
  ]));
  assert.equal(lines[1], "Odd,2,,,,,,4");
  assert.equal(lines[2], "NoTeam,,1,1,1,1,1,1");
});
