# NFL live games (ESPN site API)

- **Module:** `sports_ingest/nfl` (M9)
- **Last verified:** 2026-12-23: `/scoreboard` for weeks 15 and 16, by hand with `curl`. Every
  game was scheduled or final. **Nothing about a game in progress has been seen live**; see below.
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

## Endpoints used

`GET https://site.api.espn.com/apis/site/v2/sports/football/nfl/scoreboard`: the current week.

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

## Known quirks

Seen in real responses:

- `score` is a string, and `"0"` before the game. `date` is UTC without seconds.
- Overtime is `status.period` 5. A tie has `winner: false` on both sides.
- `competitions[0].situation` is absent before and after a game.
- Seen status names: `STATUS_SCHEDULED` (state `pre`) and `STATUS_FINAL` (state `post`).

Assumed, to check against a capture of a live game:

- Status names `STATUS_IN_PROGRESS`, `STATUS_END_PERIOD`, `STATUS_HALFTIME` and `STATUS_OVERTIME` (state `in`). Any
  other `in` status reads as in play, with a warning.
- `situation` fields `possession` (a team ID), `down`, `distance`, `yardLine`, `isRedZone`,
  `homeTimeouts` and `awayTimeouts`, and what they hold between plays.
- `yardLine` counts from the home team's goal line. Game summaries do this; the scoreboard's
  `situation` may not, which would break `yards_to_endzone`.

## Terms of use

ESPN's site API is undocumented and unsupported; use is under
[Disney's terms of use](https://disneytermsofuse.com/). Read lightly and don't redistribute.
