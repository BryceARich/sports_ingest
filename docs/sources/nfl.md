# NFL live games (ESPN site API)

- **Module:** `sports_ingest/nfl` (M9)
- **Last verified:** 2026-12-23: `/scoreboard` for weeks 15 and 16 and `/summary` for finished games, by hand with `curl`. Every
  game was scheduled or final. `/summary` was read the same day for four finished games (below). **Nothing about a game in progress has been seen live**; see below.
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
plays.flat_map(&:flags).map { |f| [f.infraction, f.team_id, f.status, f.yards] }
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

In summaries of finished games:

- Plays are under `drives.previous[].plays[]`; extra points and two-point tries are inside the
  touchdown play (`pointAfterAttempt`, value 2 for a successful try).
- `start.yardsToEndzone` is 0 on most plays without a snap, and `down` can be 0 or -1.
- An overturned play's text holds both rulings, split by "the play was REVERSED".

`spec/fixtures/nfl/plays.json` holds plays trimmed from two of those captures, saved on 2026-12-23
from `.../nfl/summary?event=<id>`: `401873126` (CHI at BUF) and `401873128` (BAL at PIT), both
played 2026-12-20. Also checked by hand: `401873129` (CIN at CAR) and `401671802` (JAX at CHI,
2024-10-13).

Assumed for a game in progress: `drives.current.plays[]` holds the drive being played. No safety or
turnover returned for a touchdown has been seen.

## Penalty flags

Checked 2027-01-02 on 27 finished games from weeks 10 and 11 of 2026 (event IDs
401873052, 401873053, 401873058, 401873056, 401873060, 401873057, 401873059, 401873055, 401873054,
401873062, 401873061, 401873063, 401873064, 401873065, 401873066, 401873070, 401873071, 401873073,
401873072, 401873067, 401873076, 401873068, 401873074, 401873075, 401873069, 401873077, 401873078). A flag reads
`Penalty on TEAM-Player, Infraction, outcome` (`PENALTY` when enforced); the player is left out for a team
foul, and one play can have several. The outcome is `N yards` (accepted), `declined`, `offsetting`, `superseded`, or on a
kickoff foul `placed at <spot>`. Team codes in text differ from ESPN's own for `ARZ`, `BLT`, `CLV`, `HST`,
`LA` and `WAS`. The `penalty` field on a play holds only one flag and isn't read (ADR 0185).

## Terms of use

ESPN's site API is undocumented and unsupported; use is under
[Disney's terms of use](https://disneytermsofuse.com/). Read lightly and don't redistribute.
