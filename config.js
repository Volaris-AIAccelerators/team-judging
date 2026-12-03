// Public Supabase settings for the judging page.
// The anon key is meant to be public: the page can only call the RPCs
// submit_score, my_scores, get_leaderboard, clear_all_scores and export_scores
// (the last three require the admin password) and read the judge_stats view.
export const SUPABASE_URL = "https://bmsukxtkaurftcncufuv.supabase.co";
export const SUPABASE_ANON_KEY =
  "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImJtc3VreHRrYXVyZnRjbmN1ZnV2Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTYyODgyMjUsImV4cCI6MjExMTg2NDIyNX0.fEmo2Efcfmtc02kqyhnIe8kdWSnOo6g0YXpCiZV-XFE";
