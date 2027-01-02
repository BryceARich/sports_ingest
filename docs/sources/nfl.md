# NFL live games (ESPN site API)

- **Module:** `sports_ingest/nfl` (M9)
- **Last verified:** 2026-12-25 (UTC): one whole game live, HOU at PHI (`401873140`, played the evening of 2026-12-24 US
  Eastern), `/scoreboard` about every 10 seconds (1101 reads) and `/summary` about every 60 (185), no failed request.
  Also scoreboards for weeks 15 and 16 and summaries of finished games, read 2026-12-23.
- **Default raw-cache TTL:** 3600 seconds (`SPORTS_INGEST_TTL_NFL`); `NFL.scores` uses 5.

Public and undocumented. Separate from [ESPN Fantasy](espn.md): no cookies are ever sent.

## Usage

```ruby
require "sports_ingest/nfl"

games = SportsIngest::NFL.scores          # this week's games
game = games.find(&:live?)
"#{game.away_team.tri_code} #{game.away_team.score} @ #{game.home_team.tri_code} #{game.home_team.score}"
game.phase                                # => :in_progress
[game.quarter, game.clock]                # => [2, "12:34"]
[game.possession, game.down, game.distance, game.yards_to_endzone, game.red_zone]
SportsIngest::NFL::PollInterval.for(game) # => 10
```

```ruby
plays = SportsIngest::NFL.plays(game.id)  # every play so far, in game order
plays.flat_map(&:marks).map { |m| [m.kind, m.team_id, m.player] }
```

A play can gain a mark on a later read, or lose one after a review, so remember (play ID, kind) for what you've handled
([ADR 0169](../adr/0169-nfl-plays-marked-from-score-and-ruling.md)).

## Endpoints used

`GET https://site.api.espn.com/apis/site/v2/sports/football/nfl/scoreboard`: the current week.

`GET .../apis/site/v2/sports/football/nfl/summary?event=<id>`: `NFL.plays`, cached 5 seconds. Each
response is about half a megabyte, so read it when a score or possession changes, not every poll.

`GET .../apis/site/v2/sports/football/nfl/teams`: not called by the gem. The team table spec's
fixture, `spec/fixtures/nfl/teams.json`, is ESPN's response saved on 2026-12-23, trimmed to
`id`, `abbreviation`, `displayName`, `color` and `alternateColor`; it wasn't built from the
gem's table. It matched the live response again that day. To re-record:

```sh
curl -s https://site.api.espn.com/apis/site/v2/sports/football/nfl/teams |
  jq -c '[.sports[0].leagues[0].teams[].team|{id,abbreviation,displayName,color,alternateColor}]'
```

## Auth

None.

## Rate limits

None published. The shared HTTP client's per-host limit applies.

## Fields checked

| Field | Result | Notes |
|---|---|---|
| Quarter, clock, score | confirmed | `status.period`, `status.clock` (seconds left), `score` (a string). See "Going backwards" |
| Down, distance | confirmed | `situation.down`, `.distance`; placeholders between plays (below) |
| Yard line | confirmed | `situation.yardLine` counts from the **home** goal line: it agreed with `possessionText` in all 903 reads that had both |
| Yards to the end zone | missing from `situation` | derived: home possession `100 - yardLine`, away `yardLine` |
| Possession | confirmed | `situation.possession`, a team ID; absent on kickoffs and right after a touchdown or field goal |
| Red zone | confirmed | `situation.isRedZone` matched "20 yards or less" in every read with a down; it stays `true` after a score |
| Timeouts left | confirmed on the scoreboard, missing from the summary | `situation.homeTimeouts`, `.awayTimeouts` |
| Play ID, type, team, clock | confirmed | summary plays; a play's type can be corrected later (one went from 24 to 5) |
| Play down, distance, yards to end zone | confirmed, with placeholders | `start.down`, `.distance`, `.yardsToEndzone` |
| Finished games keep plays | confirmed | all IDs seen live were in the final summary |
| Finished games keep timeouts left and red zone | missing | only `Timeout` plays, with `timeout: true` on the calling team in `teamParticipants` |
| Plays during a game | confirmed | `drives.previous[].plays[]` plus `drives.current.plays[]`; `current` is gone once final |

## Sample shapes

One scoreboard event, trimmed (more in `spec/fixtures/nfl/live_scoreboard.json`):

```json
{"status": {"clock": 295.0, "displayClock": "4:55", "period": 1,
            "type": {"name": "STATUS_IN_PROGRESS", "state": "in", "completed": false}},
 "competitions": [{"situation": {"down": 1, "distance": 10, "yardLine": 16, "downDistanceText": "1st & 10 at PHI 16",
                                 "possessionText": "PHI 16", "possession": "34", "isRedZone": true,
                                 "homeTimeouts": 3, "awayTimeouts": 3,
                                 "lastPlay": {"type": {"id": "24", "text": "Pass Reception"}}}}]}
```

## Status names

| `type.name` | state | Seen |
|---|---|---|
| `STATUS_SCHEDULED` | `pre` | yes |
| `STATUS_IN_PROGRESS` | `in` | yes, including during timeouts and the two-minute warning |
| `STATUS_END_PERIOD` | `in` | yes |
| `STATUS_HALFTIME` | `in` | yes |
| `STATUS_FINAL` | `post` | yes; an overtime final has `detail` "Final/OT" and period 5 |
| `STATUS_OVERTIME` | `in` | **never**: no live overtime has been seen |

Any other `in` status reads as in play, with a warning.

## Known quirks

The situation between plays:

- After a touchdown or field goal: `down` -1, `yardLine` 0 or 100, `isRedZone` `true`, no possession.
- After an extra point: 1st and 10 at the kickoff spot, possession naming the team that scored, and
  no `downDistanceText`. A timeout then shows `down` -1 and `distance` 0.
- On a kickoff: a down and spot, but no possession.
- At halftime: 0 timeouts for both teams, then 3, with a placeholder down and no possession.
- At the end of a quarter the down and spot stay, and the last play can already read "End Period"
  while the status is still in progress.
- There is no `situation` before and after a game.

Going backwards (every live read compared with the one before):

- At halftime the away score read 10, then **7** (2026-12-25T02:40:12Z), then 10 again by 02:40:23Z.
- The fourth-quarter clock went up once, 0:54 to 0:55, at a penalty.
- The period never went backwards, and timeouts only went up at the halftime reset.

Other:

- `score` is a string, and `"0"` before the game. `date` is UTC without seconds.
- Overtime is `status.period` 5. A tie has `winner: false` on both sides.

In summaries:

- Extra points and two-point tries are inside the touchdown play (`pointAfterAttempt`). A try was good only if the
  play added 8: its `value` alone is not proof. A try whose text ends on "ATTEMPT FAILS" is never marked.
- `start.yardsToEndzone` is 0 on most plays without a snap, and `down` can be 0 or -1.
- An overturned play's text holds both rulings, split by "the play was REVERSED".

## Play types seen

ID and name, across the live game and the finished summaries: 2 End Period, 3 Pass Incompletion,
5 Rush, 7 Sack, 8 Penalty, 9 Fumble Recovery (Own), 12 Kickoff Return (Offense), 21 Timeout,
24 Pass Reception, 26 Pass Interception Return, 29 Fumble Recovery (Opponent), 52 Punt, 53 Kickoff,
59 Field Goal Good, 60 Field Goal Missed, 61 Extra Point Good (scoreboard `lastPlay` only),
65 End of Half, 66 End of Game, 67 Passing Touchdown, 68 Rushing Touchdown, 74 Official Timeout,
75 Two-minute warning, 79 End of Regulation.

Touchdowns are 67 and 68, field goals 59 and 60, interceptions 26, fumble recoveries 9 and 29 (summaries may
also use other types for turnovers; see ADR 0169). Two-point tries have no type of their own: they sit inside the
touchdown play.

**Never seen:** a safety, a turnover returned for a touchdown, live overtime.

## Fixtures

`spec/fixtures/nfl/`, described in its README. `plays.json` holds plays from `401873126` (CHI at
BUF) and `401873128` (BAL at PIT), both played 2026-12-20. Summaries of `401873129` (CIN at CAR) and
`401671802` (JAX at CHI, 2024-10-13) were also checked by hand. Full captures are kept outside the repo.

## Terms of use

ESPN's site API is undocumented and unsupported; use is under
[Disney's terms of use](https://disneytermsofuse.com/). Read lightly and don't redistribute.
