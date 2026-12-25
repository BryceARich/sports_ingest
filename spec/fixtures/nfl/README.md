# NFL fixtures

ESPN site API responses, trimmed to the fields the gem and its specs read.

- `scoreboard.json`: two games from the scoreboard saved 2026-12-23 (scheduled, and a final overtime tie).
- `live_scoreboard.json`: one event per case. All but two cases are single reads of HOU at PHI
  (`401873140`), recorded live on 2026-12-24 (US Eastern). `final_overtime` is BAL at PIT
  (`401873128`, week 15). **`overtime_hand_made` is not a capture**: no live overtime has been seen,
  so it is `in_play` with the period, clock and status name changed to what the gem assumes.
- `plays.json`: plays from finished games.
- `teams.json`: ESPN's team list.
