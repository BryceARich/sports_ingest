# NHL

- **Module:** `sports_ingest/nhl` (M2)
- **Last verified:** 2026-11-22: every endpoint below returned 200 with the expected top-level
  keys, by hand with `curl`, during the 2026-27 regular season. The stats `skater/summary`
  call, `/standings/2026-11-22` and the stats `/team` list were also recorded as fixtures on
  2026-11-22 (`spec/fixtures/cassettes/nhl/`). `/schedule/2026-11-16`, `/club-schedule/TOR/week/2026-11-16`
  and `.../2026-11-23`, and `/club-schedule/TOR/month/2026-11` were recorded on 2026-11-23, and `/score/now` (redirecting
  to `/score/2026-11-23`, one game live) the evening of 2026-11-23; `/score/now` again later that evening
  (a power play, an intermission and finals) and `/score/2026-11-11` (overtime and shootout finals).
  `/gamecenter/{gameId}/right-rail` was recorded on 2026-12-04 for a live game (with `/score/2026-12-04`),
  a finished one and one not yet started.
- **Default raw-cache TTL:** 3600 seconds (`SPORTS_INGEST_TTL_NHL`); live-game calls will want far
  less (the polling helper, M2-10).

Two public hosts, neither documented by the NHL. Both sit behind Cloudflare.

## Usage

### NHL schedule

```ruby
require "sports_ingest/nhl"

games = SportsIngest::NHL.schedule(date: "2026-11-23")
game = games.first
"#{game.away_team.tri_code} @ #{game.home_team.tri_code}" # => "CBJ @ NJD"
game.start_time     # => 2026-11-24 00:00:00 UTC; game.date is the local date, 2026-11-23
game.state          # => :scheduled, then :pregame, :live, :final

SportsIngest::NHL.schedule(from: "2026-11-23", to: "2026-11-30", team: "TOR") # a range, one team
SportsIngest::NHL.schedule(team: "TOR", month: "2026-11")
SportsIngest::NHL.schedule(team: "TOR", season: 2026) # 2026-27, preseason and playoffs included
```

### NHL scores

One request for all of today's games, light enough to poll from a Pi:

```ruby
scores = SportsIngest::NHL.scores # today, by the NHL's date; or scores(date: "2026-11-22")
live = scores.find(&:live?)
"#{live.away_team.tri_code} #{live.away_team.score} @ #{live.home_team.tri_code} #{live.home_team.score}"
live.period         # => 1 (4 is overtime, 5 a shootout in the regular season)
live.clock          # => "08:16"; also seconds_remaining, clock_running, in_intermission
live.game           # => the NHL::Game, as the schedule returns it
live.phase          # => :regulation; or :pre, :intermission, :overtime, :shootout, :final
live.home_shots     # => 10 (shots on goal; away_shots too)
live.power_play     # => :away, :home or nil
live.situation&.strength(:away) # => "5v4"; also clock (penalty time left) and empty_net
```

Each is an `NHL::GameScore`. Scores stay fresh in the raw cache for 30 seconds
(`NHL::Scoreboard::TTL`), not the hour schedules get.

To decide how long to wait before reading a game again, `NHL::PollInterval` maps its phase to
seconds (60 before the game, 10 while play is live, 30 between periods, `nil` once it's final):

```ruby
SportsIngest::NHL::PollInterval.for(live)          # => 10
SportsIngest::NHL::PollInterval.for_phase(:final)  # => nil: stop polling
```

### NHL goals

Goals from one game's play-by-play, and the ones a poll didn't have before:

```ruby
before = SportsIngest::NHL.goals(2026020378)
# ...a few seconds later...
after = SportsIngest::NHL.goals(2026020378)
goal = SportsIngest::NHL.new_goals(previous: before, current: after).first
goal.period          # => 2
goal.time_in_period  # => "19:46"
goal.strength        # => "SH"; also "EV", "PP", "EN" (empty net)
goal.scorer_id       # => 8482451 (NHL player ID); assist_ids => [8476923, 8485469]
goal.side            # => :away; home_score, away_score after the goal
```

Each is an `NHL::Goal`. Shootout attempts aren't goals and are left out (ADR 0020).

### NHL plays

Every play of a game, live or finished, and the payload to save and read back (ADR 0170):

```ruby
plays = SportsIngest::NHL.plays(2026020378)
plays.select(&:goal?).map { [it.period, it.clock, it.team, it.scorer_id] }
payload = SportsIngest::NHL.play_by_play(2026020378)   # save this as JSON
SportsIngest::NHL::Plays.parse(payload) == plays       # read it back later
plays.select { it.type == "penalty" }.map { [it.infraction, it.severity, it.penalty_minutes] }
```

It is assumed, not yet seen live, that a corrected play keeps its ID and an overturned goal leaves the list.

### NHL team stats

One game's team stats, home and away, while it's on or after:

```ruby
stats = SportsIngest::NHL.team_stats(2026020378) # one request per game
stats.reported?                    # => true; false before the game starts, every field nil
stats.home.shots                   # => 30 (shots on goal)
stats.home.hits                    # => 17; also blocked_shots, giveaways, takeaways, penalty_minutes
stats.away.faceoffs_won            # => 22, of faceoffs_taken (45)
stats.away.faceoff_pct             # => 0.488889
stats.home.power_play.to_s         # => "0/3"; also goals and opportunities
```

Each is an `NHL::GameStats`, fresh in the raw cache for 30 seconds. While a game is live, read it
on the same schedule as the score (`NHL::PollInterval`, below). Missed shots, shot attempts and
time of possession aren't in it (ADR 0123).

### NHL standings

```ruby
require "sports_ingest/nhl"

standings = SportsIngest::NHL::Standings.fetch(date: "2026-11-22") # no date: today
car = standings.find("CAR")
car.record                     # => "18-3-3"
car.points                     # => 39
car.home.wins                  # => 8
standings.division("Metropolitan").map(&:tri_code)
```

Each `Standing` carries `team_id` from `SportsIngest::Teams`, ranks, the clinch letter and
`home` / `road` / `last_10` records. Other NHL paths go through `SportsIngest::NHL::Client`
(`get_json`, `stats_json`).

### NHL rosters

```ruby
require "sports_ingest/nhl"

rosters = SportsIngest::NHL::Rosters.new
players = rosters.fetch("EDM")             # current season; any team code works
rosters.fetch("EDM", season: 2024)         # 2024-25 as it stood after the season, offseason trades included

mcdavid = players.find { it.last_name == "McDavid" }
mcdavid.id          # => "8478402", the NHL ID and canonical ID
mcdavid.position    # => "C" (C, L, R, D or G); also forward?, defense?, goalie?
mcdavid.birth_date  # => #<Date: 1997-01-13>
```

Each roster is also saved to the processed cache under `nhl/rosters/<TEAM>/<20242025 or current>`.

### NHL player details and game logs

```ruby
require "sports_ingest/nhl"

mcdavid = SportsIngest::NHL.player(8478402)
mcdavid.player.birth_date               # => #<Date: 1997-01-13>; the same Player a roster gives
mcdavid.player.shoots_catches           # => "L"
mcdavid.draft.overall_pick              # => 1
mcdavid.career_regular_season.points    # career NHL totals; also career_playoffs
mcdavid.nhl_seasons.map(&:season)       # one StatLine per NHL season and team; seasons has every league

log = SportsIngest::NHL.game_log(8478402, season: 2025)  # 2025-26 regular season, oldest game first
SportsIngest::NHL.game_log(8478402, season: 2025, game_type: :playoffs)
SportsIngest::NHL.game_log(8478402)                      # the NHL's current log (this season, or the playoffs)
log.first.toi_seconds                   # skater and goalie stats share GameLogEntry; the rest are nil
```

Details are saved to the processed cache under `nhl/players/<id>`, game logs under
`nhl/game_logs/<id>/<20252026>/<regular or playoffs>`.

### NHL season stat tables

```ruby
require "sports_ingest/nhl"

skaters = SportsIngest::NHL.skater_stats                 # last 3 seasons, regular season (the default)
SportsIngest::NHL.skater_stats(last: 5)
SportsIngest::NHL.goalie_stats(seasons: [2024, 2025], game_type: :playoffs)

row = skaters.max_by { it.stats.points }
row.player_id                           # => "8478402", the NHL ID
row.teams                               # => ["EDM"]; a traded player lists every team that season
row.stats.avg_toi_seconds               # the same StatLine player details use
```

The current season turns over on October 1, so `last: 3` in the summer still counts the season
that just ended. Each season is one table of 100-row pages (~10 for skaters, 1 or 2 for goalies),
saved to the processed cache under `nhl/season_stats/<skaters|goalies>/<20252026>/<regular|playoffs>`.

## Endpoints used

### Web API: `https://api-web.nhle.com/v1`

| Path | Returns | Issue |
|---|---|---|
| `/schedule/{YYYY-MM-DD}` | the week (`gameWeek`) starting on that date | M2-02 |
| `/club-schedule-season/{TEAM}/{season}` | one team's season, e.g. `TOR/20252026` (~190 KB) | M2-02 |
| `/club-schedule/{TEAM}/week/{YYYY-MM-DD}` | one team's games in the 7 days from that date (~6 KB) | M2-02 |
| `/club-schedule/{TEAM}/month/{YYYY-MM}` | one team's games in that month (~26 KB) | M2-02 |
| `/score/{YYYY-MM-DD}`, `/score/now` | that day's games with `gameState`, scores, `clock`, `periodDescriptor`, per-team `sog`, `situation`, `goals` (~25 to 40 KB) | M2-03, M2-04 |
| `/scoreboard/now` | several days of games around today (~160 KB); not used, `/score` is lighter | — |
| `/gamecenter/{gameId}/landing` | one game: state, `clock`, `periodDescriptor`, `sog`, `situation`, summary (~10 KB); not used yet, `/score` covers live state (ADR 0019) | — |
| `/gamecenter/{gameId}/boxscore` | box score | M2-04 |
| `/gamecenter/{gameId}/right-rail` | `teamGameStats` (once the game starts), linescore, shots by period (~5 KB) | M2-13 |
| `/gamecenter/{gameId}/play-by-play` | every event, including goals with strength and assists | M2-05, M9-05 |
| `/standings/{YYYY-MM-DD}` | standings as of that date; also checks the team table's codes, names, conference and division | M2-06, M2-01 |
| `/roster/{TEAM}/{season}` | current roster by position | M2-07 |
| `/player/{playerId}/landing` | bio, career totals, last games | M2-08 |
| `/player/{playerId}/game-log/{season}/{gameType}` | game log; `gameType` 2 = regular season, 3 = playoffs | M2-08 |

### Stats REST API: `https://api.nhle.com/stats/rest/en`

| Path | Returns | Issue |
|---|---|---|
| `/skater/summary?cayenneExp=...` | skater season totals | M2-09 |
| `/skater/realtime?cayenneExp=...` | skater hits, blocked shots, giveaways, takeaways, missed shots per season (same query shape) | M2-14 |
| `/goalie/summary?cayenneExp=...` | goalie season totals | M2-09 |
| `/team` | every team the NHL has had: `id`, `triCode`, `fullName`, `franchiseId`; checks the team table's IDs | M2-01 |

Season tables need exactly this shape (#144; `NHL::Client#season_params` builds it): `cayenneExp=gameTypeId=2
and seasonId<=20252026 and seasonId>=20252026`, `isAggregate=false`, `isGame=false`, `sort` on `playerId`
ascending, plus `start` and `limit`. The response is `{"data": [...], "total": N}`.

### Daily live check

CI is offline, so it can't see the NHL change. `.github/workflows/live-check.yml` runs `script/live-check`
every day at 09:17 UTC (and on demand: Actions, "Live check", Run workflow). It makes one small request
(`limit: 1` for the stats tables) per endpoint above that the gem reads, through `NHL::Client` so the real
request shape is used, and checks for a 200 and the expected fields in the first row. It pins a past
season (2024-25), game and player, so it passes any day of the year; it doesn't test today's games.

- **Failure:** opens one issue labelled `live-check` with each failing endpoint, its status and the API's
  error code (for example `Unsupported request (SEASON)`), or comments on the one already open, only when the set of failing endpoints changes.
- **Recovery:** the next passing run comments and closes it.
- **Scope:** only the first row of each list is checked, so it catches a changed request shape or renamed fields, not every odd row.
- **Idle repos:** GitHub stops scheduled workflows after 60 days without repo activity; if no issue has come for a while, check the Actions tab.
- **Not a PR gate:** it has no `pull_request` trigger. ESPN and the licensed sources are out of scope: they
  need secrets, and Actions has none.
- **Locally:** `script/claude/run script/live-check`.
- **Adding an endpoint:** add a `Check` to `script/lib/live_check.rb`.

Quick check:

```bash
curl -s https://api-web.nhle.com/v1/score/$(date +%F) | head -c 300
curl -s 'https://api.nhle.com/stats/rest/en/skater/summary?limit=1&start=0&isAggregate=false&isGame=false&sort=%5B%7B%22property%22:%22playerId%22,%22direction%22:%22ASC%22%7D%5D&cayenneExp=gameTypeId=2%20and%20seasonId%3C=20252026%20and%20seasonId%3E=20252026'
```

## Auth

None.

## Rate limits

None published, and none hit during verification. Responses carry short CDN caching
(`Cache-Control: max-age` of roughly 10 to 20 seconds), so polling faster than that returns the
same data. Send the gem's `User-Agent` and keep request rates modest: one poll per game every few
seconds at most while live.

## Known quirks

- **`now` paths redirect.** `/standings/now`, `/roster/{TEAM}/current`, `/schedule/now` and
  `/score/now` answer `307` with a `Location` holding the concrete date or season. The HTTP client
  has to follow redirects, and the raw cache should key on the URL that was asked for.
- **Seasons are 8-digit strings** like `20252026`, not the `seasons: [2025]` convention
  (ADR 0006). Convert at the adapter edge; a season `2025` means the one starting in fall 2025.
- **Game IDs encode season and type**: `2026020359` is 2026-27 (`2026`), regular season (`02`),
  game 359.
- **Stats REST paging caps at 100 rows.** `limit` above 100, or `-1`, still returns 100 rows; read
  `total` and page with `start`.
- **Stats REST validates the query strictly (since 2026-12-20).** The old `seasonId=X and gameTypeId=Y`
  answers `400 {"message":"Unsupported request (SEASON)"}`. Other codes seen: `GAME_TYPE`, `MISSING_RANGE`,
  `CANONICAL_ORDER` (clause order), `PARAM` (missing `isAggregate`, `isGame`, `sort`, `start` or `limit`), `SORT`
  (only `playerId` ascending). It isn't throttling, which would be 429 or 503. The gem puts the code in the
  `HTTPError` message.
- **Stats REST without `cayenneExp`** returns `500` (`Exception processing Agrest request`). A
  malformed `cayenneExp` returns the same message. Treat both as a request bug, not an outage.
- **The stats `/team` list keeps old teams under current tri-codes.** `UTA` is both 59 (Utah
  Hockey Club) and 68 (Utah Mammoth, the current one). Take current IDs from game or schedule
  payloads (`homeTeam.id`), or from `SportsIngest::Teams`, not by tri-code from `/team`.
- **Schedule weeks start on the date asked for.** `/schedule/{date}` returns seven days from
  that date (`gameWeek`), and `nextStartDate` is the day after the last one. Games in a week have
  no `gameDate`; the day's `date` is the game date, local to the venue (a late Pacific start falls
  on the next day in `startTimeUTC`). Club schedules carry `gameDate` on each game. A club
  week's `nextStartDate` jumps over the off-season (`week/2026-07-01` → `2026-09-16`), and the
  club month's `nextMonth` likewise skips empty months. `club-schedule-season` ignores query
  parameters such as `startDate`; use the week or month endpoints for less.
- **Scores and outcomes appear once a game starts.** `homeTeam.score` / `awayTeam.score` are
  absent before then; `gameOutcome.lastPeriodType` (`REG`, `OT`, `SO`) is there once it's final.
  `gameState` runs `FUT`, `PRE`, `LIVE` (`CRIT` late in close games), `FINAL`, then `OFF` when
  stats are official. `OVER` also appears for finished games (seen in game 2026020403); the gem
  reads it as `:final`. The gem reads codes it doesn't know as `:unknown` (`:other` for
  `gameType`) and warns, rather than failing (ADR 0017).
- **Scores (`/score/{date}`):** each game carries `gameDate`, unlike schedule weeks. `clock`
  (`secondsRemaining`, `running`, `inIntermission`), `period` and `periodDescriptor`
  (`number`, `periodType` `REG`/`OT`/`SO`) are absent until the game starts (`FUT`, `PRE`); a final
  game keeps its last period and what was left on its clock: `00:00`, except an overtime that ended
  early (`04:13`). A shootout is period 5 with `periodType` `SO`. Teams carry `sog` (shots on goal)
  once the game starts. `goals` lists every goal with scorer and assists (M2-05 reads goals from the play-by-play instead,
  ADR 0020).
- **`situation` (in `/score` and `/gamecenter/.../landing`):** present only while a game isn't
  five-on-five with both goalies in. `situationCode` is four digits: away goalie (0/1), away
  skaters, home skaters, home goalie (`"1541"` is an away power play, 5v4). Each side has `abbrev`,
  `strength` (skaters) and sometimes `situationDescriptions` (`PP`; `EN` for a pulled goalie);
  `secondsRemaining` / `timeRemaining` is the penalty time left. Recorded 2026-11-23 (ADR 0019). `/score/now` redirects to the NHL's current date (ET), which can
  differ from the caller's local date late at night.
- **Team stats (`/gamecenter/{id}/right-rail`):** `teamGameStats` is a list of
  `{category, awayValue, homeValue}`: `sog`, `faceoffWinningPctg` (a share, 0 to 1), `faceoffWins`
  (a string, won/taken: `"22/45"`), `powerPlay` (`"1/3"`), `powerPlayPctg`, `pim`, `hits`,
  `blockedShots`, `giveaways`, `takeaways`. No missed shots. The list is absent before the game
  starts (seen in `FUT`; `PRE` not checked), and the payload names neither the game nor its state.
  It's cached apart from `/score`, so shots can differ between the two (27 against 26 in the live
  recording).
- **2026-27 has 84 regular-season games per team** (82 before), plus preseason games, some
  split-squad (`homeSplitSquad`), in the club schedule.
- **Standings rows have no team ID.** Map `teamAbbrev` through `SportsIngest::Teams` (M2-06 does).
  `wildcardSequence` is `0` for a team in its division top three, and `placeName` reads
  "NY Rangers" / "NY Islanders" where `teamName` says "New York". `/standings/{date}` for an
  off-season date may come back with an empty `standings` list (unverified; `Standings` handles it).
- **Unknown IDs return `404`** (e.g. `/player/1/landing`); map that to `SportsIngest::NotFound`.
- **Rosters:** `/roster/{TEAM}/{season}` returns `forwards`, `defensemen` and `goalies`. Names and
  birth cities are localized objects (`{"default": "Jiří", "cs": ...}`); `sweaterNumber` and
  `birthStateProvince` are often missing. A team code with no roster that season (e.g.
  `ARI/20232024`) answers `200` with `{}`; an unknown code answers `404` with an HTML page.
  Recorded as `nhl/roster_edm_20252026` on 2026-11-23.
- **A past season's roster is an offseason snapshot, not everyone who played.** Checked on
  2026-11-23 against 2024-25 and 2023-24 (dates of moves are from memory, not the API):
  - **Mid-season and offseason trades:** players are listed under the team they were with at the
    snapshot. Rantanen (COL, CAR, DAL in 2024-25) is only on DAL's; Coyle and Wood, who finished
    2024-25 with COL, are on CBJ's; Dobson, traded NYI to MTL at the June 2025 draft, is on MTL's.
  - **2024-25 looks like June 30:** UFAs who left on July 1 are still on their old team (Marner on
    TOR, not VGK; Ehlers on WPG, not CAR), and 2025 draft picks aren't listed (Schaefer isn't on NYI).
  - **2023-24 differs:** Stamkos, a UFA who left TBL for NSH on July 1, 2024, is on neither roster,
    and the rosters are small (TBL 18, NSH 15 against 23 to 42 per team for 2024-25). Guentzel,
    whose rights TBL got in June 2024, is on TBL's. Whether expiring contracts are listed depends
    on the season.
  - **Who played is missing:** players traded away and most call-ups aren't listed (COL used 43
    skaters in 2024-25; its roster lists 21). For who played for a team in a season, use game logs
    or the stats REST tables (M2-08, M2-09).
- **Player landing and game logs:** `/player/{id}/landing` has the roster's bio fields (plus
  `isActive`, `currentTeamAbbrev`, `draftDetails`, missing for undrafted players), `careerTotals`
  (`regularSeason`, `playoffs`; NHL only) and `seasonTotals`, one row per season, game type and
  team in every league (junior, international), oldest first. Skater rows have `avgToi`, goalie
  rows `timeOnIce` (total, e.g. `"7578:38"`), `savePctg`, `goalsAgainstAvg`, `wins`. Game logs list
  games **newest first**; a season with no games answers `200` without a `gameLog` key. `/game-log/now`
  is the current season and game type (the playoffs while they're on). In `last5Games`, goalie rows
  say `penaltyMins`, not `pim`. Recorded as `nhl/player_8478402_*` (McDavid) and
  `nhl/player_8479361_*` (a goalie) on 2026-11-23.
- **Season stat tables:** `skater/summary` and `goalie/summary` give one row per player per
  season and game type, a traded player's teams joined in `teamAbbrevs` (`"TOR,EDM"`). Skater rows
  say `skaterFullName`, `positionCode`, `penaltyMinutes`, `ppGoals`, `shootingPct`, `faceoffWinPct`
  and `timeOnIcePerGame` (seconds, a float); goalie rows say `goalieFullName`, `goalsAgainstAverage`,
  `savePct` and `timeOnIce` (total seconds, an integer) and have no position. Without `sort` the
  order isn't stable across pages; the gem sorts by `playerId`. A regular season is ~800 to 950
  skaters (~10 pages) and ~100 goalies (1 to 2 pages). `cayenneExp` also takes ranges
  (`seasonId>=20242025 and seasonId<=20252026`), unused. Playoff goalie tables (~25-28 rows, one page) are
  recorded as `nhl/stats_goalie_summary_2022_to_2026_playoffs` on 2026-11-23 to keep the cassette
  small; skater fields are checked against `nhl/stats_skater_summary_limit_1`.
- **Skater hits and blocks:** `skater/realtime` has one row per player per season and game type with
  `hits`, `blockedShots`, `giveaways`, `takeaways`, `missedShots` (and per-60 and shot-attempt
  fields); the gem maps the first four, only for `skaters(realtime: true)` (a second table, so twice the requests). `/player/{id}/landing` has hits and blocks only inside
  `awards[].seasons[]`, not `seasonTotals`. Missed shots are in `skater/realtime`, unmapped. Per-game
  values would need `isGame=true`, not read yet. Playoff tables for 2023-24 and 2024-25 are recorded
  as `nhl/stats_skater_realtime_2023_2024_playoffs`, trimmed to three rows a table, on 2026-12-20.
  See ADR 0136.
- **Shapes change between seasons** without notice. Re-record fixtures at the start of each
  season and update the date above.

## Penalty plays

Verified 2027-01-02 on games 2025020001 to 2025020120 (973 `penalty` plays). `details` has `descKey`,
`typeCode` and `duration` on all of them; `committedByPlayerId` is missing only on bench penalties
(`BEN`), which carry `servedByPlayerId`. A `delayed-penalty` play names only the team.

- **Severities (`typeCode`, minutes):** `MIN` 2 or 4, `MAJ` 5, `BEN` 2, `MIS` 10, `GAM` 10, `PS` 0.
- **Infractions (`descKey`):** `tripping`, `hooking`, `roughing`, `interference`, `holding`, `slashing`,
  `high-sticking`, `high-sticking-double-minor`, `fighting`, `cross-checking`, `holding-the-stick`,
  `boarding`, `elbowing`, `illegal-check-to-head`, `embellishment`, `closing-hand-on-puck`,
  `delaying-game`, `delaying-game-puck-over-glass`, `delaying-game-face-off-violation`,
  `delaying-game-unsuccessful-challenge`, `delaying-game-bench`, `too-many-men-on-the-ice`,
  `interference-goalkeeper`, `goalie-leave-crease`, `misconduct`, `game-misconduct`,
  `unsportsmanlike-conduct`, `abusive-language`, `abuse-of-officials`, `instigator`,
  `instigator-misconduct`, `roughing-removing-opponents-helmet`, `playing-without-a-helmet`, `bench`,
  and on a penalty shot a `ps-` key. The one seen was `ps-tripping-on-breakaway`.

The list isn't closed; a key not on it passes through. An empty key or type reads as `nil`.

Coincidental penalties are separate `penalty` plays sharing a period and `timeInPeriod`, each with its own
`eventId` and team: 81 stoppages in these games had two or more, 77 of them against both teams.

## Terms of use

The NHL publishes no terms for these APIs. The content belongs to the NHL, and NHL.com's terms of
use (<https://www.nhl.com/info/terms-of-service>) cover the site's data. Our reading: fine for
personal, non-commercial tools at modest request rates; don't redistribute bulk data or present it
as official.
