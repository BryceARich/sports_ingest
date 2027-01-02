# College football (ESPN)

- **Last verified:** 2027-01-01, by hand with `curl`: the two team responses, and scoreboards and summaries of
  finished games. **Nothing about a game in progress has been seen live.**

The team table (`Teams`, `league: :ncaaf`, [ADR 0187](../adr/0187-college-football-is-a-league-of-its-own.md))
comes from two public responses under `https://site.api.espn.com/apis`, read on 2027-01-01:

| Path | Gives |
|---|---|
| `site/v2/sports/football/college-football/teams?limit=1000` | every team ESPN knows (763, FBS or not): ID, codes, names, colors |
| `v2/sports/football/college-football/standings?group=80` | the FBS conferences and who is in each (138 teams in 2026) |

The first has no conference and the second no colors, so they're joined on the team ID. The Sun Belt's
teams are under its two divisions, not the conference itself. A trimmed copy of both is the fixture
`spec/fixtures/nfl/college_teams.json`.

## Live games

- **Module:** `sports_ingest/ncaaf` ([ADR 0188](../adr/0188-college-games-reuse-the-nfl-readers.md)); its models
  and usage are the [NFL's](nfl.md).
- `GET .../apis/site/v2/sports/football/college-football/scoreboard?groups=80&limit=500`: FBS games of the
  current week, FCS opponents included. `&dates=YYYYMMDD` gives one day's.
- `GET .../college-football/summary?event=<id>`: one game's plays.

```ruby
require "sports_ingest/ncaaf"

games = SportsIngest::NCAAF.scores
games.first.home_team.rank        # => 13, or nil when unranked
SportsIngest::NCAAF.plays(games.first.id)
```

Look a side's team up by its ESPN ID (`side.team`), not its code: an FCS team can have an FBS team's code.

Seen in captures of finished games:

- Without `groups=80` the response holds other divisions too (111 games against 51 on 2026-11-07).
- `curatedRank.current` is 99 for an unranked team.
- Overtime is `status.period` 5 and up. From the third overtime, teams trade two-point tries (play type 15).
- A play's `homeScore` and `awayScore` can already hold a later score in overtime.
- A plain interception is play type 63, and text says `fumbled` and `muffed` in lower case.
- A reviewed play reads `<call that stands>. The previous play is under automatic review - "…". CALL OVERTURNED.
  (Original Play: …)`, or ends `CALL UPHELD`.
- Some games' play text is written another way (`J. Davison run for 1 yd, for a TD`), with no player read.

**Not yet seen:** any college game in progress, so every `situation` field, the live status names, and where
`yardLine` counts from are assumed to match the NFL's ([list](nfl.md#known-quirks)). Also unseen: a safety
in `scoringPlays`, an overturned turnover, a scoring play missing from `scoringPlays` (marked from the running
score, which may name the wrong side in overtime), and whether a finished game's rank is the rank at kickoff.

`spec/fixtures/nfl/college_scoreboard.json` and `college_plays.json` are trimmed from captures of 2027-01-01.
Summaries read: 401856658, 401858432, 401858433, 401862694, 401866682, 401868108, 401868343 and 401874298.

**Penalty flags are not read:** college text writes them differently, so `flags` is empty on every college play.

## Terms of use

As for the [NFL](nfl.md#terms-of-use): ESPN's site API is undocumented and unsupported. Read lightly and don't
redistribute.
