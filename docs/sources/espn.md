# ESPN Fantasy

- **Module:** `sports_ingest/espn` (M4), read-only
- **Last verified:** 2026-11-23 (M4-01, M4-02 stat IDs): `/seasons/2027` returned 200 (cassette
  `espn/fhl_season_2027`); unknown league IDs returned 404 with the JSON below, and an ID too big for
  ESPN returned 400. A **private** league's 401 was not seen live (none on hand); the client relies
  only on the status.
- **Client:** `SportsIngest::ESPN::Read::Client` (ADR 0032); filters with `SportsIngest::ESPN::Read::Filter`
- **League settings:** `SportsIngest::ESPN::Read::LeagueSettings`, `StatIds`, `LineupSlots`, `Positions` (ADR 0033)
- **Default raw-cache TTL:** 900 seconds (`SPORTS_INGEST_TTL_ESPN`)

## Usage

### ESPN Fantasy

Read-only. Public leagues need nothing; for a private league, set the `espn_s2` and `SWID` cookies
from a logged-in browser in `SPORTS_INGEST_ESPN_S2` / `SPORTS_INGEST_ESPN_SWID` (or
`SportsIngest.configure`). Without them, a private league raises `SportsIngest::AuthError`.

```ruby
require "sports_ingest/espn"

espn = SportsIngest::ESPN::Read::Client.new(game: :hockey) # or :football
league = espn.league(12_345, season: 2027, views: %w[mSettings mTeam])
league.dig("settings", "name")

espn.get_json("seasons/2027/players", views: ["kona_player_info"],
  filter: SportsIngest::ESPN::Read::Filter.players(limit: 50, status: :free_agent, sort_percent_owned: true))
```

Hockey seasons are named by the year they end (2026-27 is `2027`), football by the year it starts.

League settings come back as a plain Hash: scoring as stat ID => points, per-slot points (ESPN
keeps D/ST points-allowed tiers there), roster slots and teams. `StatIds` and `LineupSlots` name
the IDs.

```ruby
settings = SportsIngest::ESPN::Read::LeagueSettings.new(game: :football).fetch(12_345, season: 2026)
settings[:scoring].to_h { |id, points| [SportsIngest::ESPN::Read::StatIds.abbrev(:football, id), points] }
# => {"PY" => 0.04, "PTD" => 4.0, "INT" => -2.0, "REC" => 1.0, ...}
settings[:scoring_by_slot]["D/ST"] # => {89 => 5.0, 90 => 4.0, ...}
settings[:roster_slots]            # => {"QB" => 1, "RB" => 2, ..., "FLEX" => 1}
settings[:teams].first             # => {id: 1, abbrev: "PUCK", name: "...", owners: ["..."]}
```

Every player's actual season totals, as raw stat lines (ESPN's stat IDs, unscored), with the same
`seasons:` / `last:` convention as the NHL (default `last: 3`). `limit:` and `offset:` page through each
season in memory: ESPN ignores its player-limit filter on this view, so one request serves every page.

```ruby
pool = SportsIngest::ESPN::Read::PlayerPool.new(game: :hockey)
pool.actual_stats(seasons: [2026], limit: 20, offset: 0).first.stats # => {"13" => 1.0, ...}
pool.actual_stats(seasons: [2026], limit: 20, offset: 20)            # no second ESPN request
```

Projected season totals (`statSourceId` 1) come from the same pool. The default is the current season
alone, and a season shares one ESPN request with `actual_stats` (ADR 0035).

```ruby
pool.projected_stats(limit: 20) # the current season, first 20 players
```

## Endpoints used

Base: `https://lm-api-reads.fantasy.espn.com/apis/v3/games/{game}`, where `game` is `fhl`
(hockey) or `ffl` (football). ESPN's season ID is the year the season **ends** for hockey
(2026-27 is `2027`) and the year it starts for football (`2026`).

| Path | Returns | Issue |
|---|---|---|
| `/seasons/{year}` | game metadata for the season | M4-01 |
| `/seasons/{year}/segments/0/leagues/{leagueId}?view=...` | a league, shaped by `view` | M4-02, M4-05, M4-06 |
| `fan.api.espn.com/apis/v2/fans/{SWID}?featureFlags=fantasy` (other host) | the account's leagues: `preferences[]` with `type.id` 9, the ID in `metaData.entry.groups[0].groupId` | M4-11 (`ESPN::Read::Leagues`, ADR 0134) |
| `/seasons/{year}/players?view=kona_player_info` | the player pool, filtered by `X-Fantasy-Filter` | M4-03 (`PlayerPool`), M4-04 |
| `/leagueHistory/{leagueId}?seasonId={year}` | past seasons of a league: a JSON array with one entry per matching season, the same shape as the league endpoint for the same views | M4-05, M4-12 |
| `/seasons/{year}/segments/0/leaguedefaults/{n}?view=mSettings` | ESPN's default settings for a league type, public (`ffl` 1 = standard, 3 = PPR; `fhl` 1 = points, 3 = H2H categories) | M4-02 (checking IDs only) |

`view` values come up per issue (`mSettings`, `mTeam`, `mRoster`, `mDraftDetail`, ...); add each one
here with what it returns when an adapter starts using it.

- **Round-one order** (M4-16): `mSettings` carries `settings.draftSettings` with `pickOrder` (team
  IDs), `orderType` and, on a scheduled league, `date` (epoch milliseconds). The public league defaults
  send `pickOrder` 1 to 10 with `orderType` `DRAFT_START` and no date (2027-01-02), so an order can be
  there before anyone draws it. **Open question (from #171):** what a real league holds before its draw,
  and its `date` field, are unchecked. Capture an undrafted league's `mSettings` to settle both.
- **`mDraftDetail`** (M4-05) adds `draftDetail` to the league and to each `leagueHistory` entry:
  `drafted`, `inProgress` and `picks`. Each pick has `overallPickNumber`, `roundId`,
  `roundPickNumber`, `teamId` (the fantasy team in that league), `playerId` (ESPN's player ID) and
  `keeper`. `SportsIngest::ESPN::Read::Drafts` reads it; the shape is from ESPN's undocumented responses
  and has not been checked against a live league yet (see the M4-05 note in the PR).

`mTeam` gives each team's `id`, `location`, `nickname`, `abbrev` and `owners` (GUIDs). `mRoster`
adds `roster.entries[]`: each has `playerId`, `lineupSlotId`, `acquisitionType` and a
`playerPoolEntry.player` with `fullName`, `proTeamId`, `defaultPositionId` and `injuryStatus`.
`SportsIngest::ESPN::Read::Rosters` reads both (M4-06, ADR 0037); its roster entries keep ESPN's
player IDs until the crosswalk (M3) maps them to NHL IDs.

Players carry a `proTeamId` (0 means free agent). It's ESPN's team ID, and maps to a team through
`SportsIngest::Teams.find_by_source_id(:espn, id, sport: client.sport)`. The sport matters: ESPN uses
the same IDs in both, so 7 is the Hurricanes in hockey and the Broncos in football. Hockey's IDs were
checked against the player pool on 2026-11-22. Football's were checked against the Fantasy API's own
team list, `/seasons/2026?view=proTeamSchedules_wl`, on 2026-12-23.
ESPN's abbreviations differ from the NHL's for `LA`, `NJ`, `SJ`, `TB` and `UTAH`.

Pass views as `views: [...]`; the client sends each as its own `view=` parameter.

### Past seasons (M4-12, checked 2026-12-20)

A read-only check of two hockey and two football leagues with `mSettings`, `mTeam`, `mRoster`
and `mDraftDetail` found:

| Season | League endpoint | `leagueHistory` |
|---|---|---|
| current (`fhl` 2027, `ffl` 2026) | 200 | 404 |
| past, 2018 on, league played it | 200, except one football league's 2025 season: 401 | 200 |
| past, before 2018 | 404 | 200 |
| a season the league didn't play | 404 | 404 |

`leagueHistory` accepts all four views. Its entries parse to the same settings and teams, except
that every roster entry has `acquisitionType: null` and `scoringPeriodId` is one lower. Rosters
from either endpoint are end-of-season rosters, not draft-day ones. fflr reports that since
August 2025 `leagueHistory` needs the `espn_s2` cookie.

`ESPN::Read::Client#league_or_history` tries the league endpoint, falls back to `leagueHistory` on
404 or 401, and raises `NotFound` when neither has the season. `LeagueSettings#fetch` and
`Rosters#fetch` go through it (ADR 0137).

### League settings (`mSettings` + `mTeam`, M4-02)

- `settings.scoringSettings.scoringItems[]`: `statId`, `points`, `isReverseItem` (lower is
  better, category leagues) and `pointsOverrides` (lineup slot ID => points). ESPN's football
  defaults score D/ST points- and yards-allowed tiers **only** through `pointsOverrides["16"]`,
  with `points` 0. `scoringType` is `H2H_POINTS`, `H2H_CATEGORY`, ...
- `settings.rosterSettings.lineupSlotCounts`: slot ID (String) => count, zero for unused slots.
- `teams[]`: `id`, `abbrev`, `name` (older seasons: `location` + `nickname`), `owners` (member
  IDs). `members[]`: `id`, `displayName`. Member IDs are SWIDs, so `LeagueSettings` drops them.

### Stat and slot IDs

ESPN doesn't publish them. `ESPN::Read::StatIds` and `ESPN::Read::LineupSlots` list only IDs checked on
2026-11-23 this way:

- **Scoring IDs:** the public `leaguedefaults` settings above, against ESPN's well-known default
  points (PY 0.04, PTD 4, INT -2, REC 1, FG0 3, FG40 4, FG50 5, FG60 6, the D/ST tiers).
- **Football stat IDs:** 345 players' 2025 season totals (`kona_player_info` on
  `leaguedefaults/3` with `filterStatsForExternalIds: [2025]`, `filterStatsForSourceIds: [0]`,
  `filterStatsForSplitTypeIds: [0]`) matched to nflverse `stats_player_reg_2025.csv`. Field-goal
  attempt and miss IDs (75, 76, 78, 79, 81, 82, 199, 200, 202, 203) agree for most kickers;
  blocked kicks seem to be counted differently.
- **Hockey stat IDs:** McDavid, Celebrini, Makar, Kucherov and Vasilevskiy's 2025-26 totals
  matched to `api-web.nhle.com` and the stats REST API. 8 and 26 are seconds; 27 is seconds per
  game.
- **Hockey 25 is shifts (M4-09, checked 2026-12-19):** ESPN's 2025-26 season totals (`seasons/2026`,
  all 1,738 players) against NHL `club-stats/{team}/20252026/2` for all 32 teams. For 850 skaters
  matched to one NHL row by name, 25 equals `avgShiftsPerGame` × `gamesPlayed` (rounded) for 834;
  the other 16 are within 20 shifts, unexplained. Named `SHFT`.
- **Inferred, not matched:** football 121, 122 and 131 (points-allowed 18-21, 22-27 and yards
  allowed 300-349) fill the gaps between matched tiers.
- **Slots:** player `eligibleSlots` by position, and the default `lineupSlotCounts`. Hockey 3 is
  `F` (ESPN's default is 9 F, 5 D, 2 G, 1 UTIL). Football 1, 19, 22, 24 and 25 (25 shows up on
  2026 rookies) are unknown.
- **Hockey checked and left unnamed (M4-09, 2026-12-19):**
  - **34** equals `30` (games played) in all 942 skater rows, so it may be a copy of GP; its own
    meaning is unconfirmed.
  - **5** appears in none of the 2025-26 season totals.
  - **12 is win percentage: wins ÷ decisions (W + L + OTL)** (M4-09, 2026-12-19). Checked against
    every goalie's 2025-26 game log (`api-web.nhle.com/v1/player/{id}/game-log/20252026/2`, `decision`
    field): all 94 goalies match exactly. Wins ÷ games played and wins ÷ games started did not match.
    Named `W%`. The denominator counts overtime losses, and it is not limited to relief appearances.
- **Football checked against nflverse 2025 (M4-09, 2026-12-19):** ESPN's 2025 season totals for
  1,719 players matched to nflverse `stats_player_reg_2025.csv` by `espn_id`. Only exact or
  rounding-level agreement names an ID. The best single nflverse column for each unnamed ID is below
  the bar (e.g. 59 vs `receiving_yards_after_catch` 446 of 453 rows, but not exact; 211 vs
  `passing_first_downs` 84%). Football 58 (`targets`, 488 of 492 rows) and 68 (`fumbles_total`,
  242 of 243) agree with their existing names. No other football ID is named this round.
- **Seen but unnamed:** hockey 5, 34; football 5-18, 27-38, 40, 45-52, 54-61, 65-71,
  155-186, 211-234 and others. Name them only after checking.

The `X-Fantasy-Filter` header is JSON, e.g. `{"players":{"limit":50}}`. Build it with
`ESPN::Read::Filter.players(limit:, offset:, ids:, status:, slot_ids:, sort_percent_owned:)` (keys
`limit`, `offset`, `filterIds`, `filterStatus` with `FREEAGENT` / `WAIVERS` / `ONTEAM`,
`filterSlotIds`, `sortPercOwned`), or `ESPN::Read::Filter.new(hash)` for other keys.

```bash
curl -s -H 'X-Fantasy-Filter: {"players":{"limit":1}}' \
  'https://lm-api-reads.fantasy.espn.com/apis/v3/games/fhl/seasons/2027/players?view=kona_player_info'
```

## Player pool stats (M4-03)

Checked 2026-11-23 against the live endpoint, reading only the response's shape (ADR 0034).

- The response is a JSON **array** of players, each with `id`, `fullName`, `proTeamId`,
  `defaultPositionId` and a `stats` array.
- A player's **season total** is the `stats` entry with `statSourceId` 0 (actual), `statSplitTypeId` 0
  and `scoringPeriodId` 0. Projections are `statSourceId` 1; weekly rows have other scoring periods.
  The stat-ID keys (`"13"`, `"25"`, ...) are ESPN's and aren't mapped to names.
- **Floors:** ESPN answers 404 for seasons it doesn't keep: hockey 2007 (404) vs 2008 (200), football
  2003 (404) vs 2004 (200), checked 2026-12-18. The client raises `SportsIngest::NotFound` naming the season.
- **Season IDs:** hockey 2026-27 is `2027`; football 2026 is `2026`.
- **Each payload carries the prior season too.** The `seasons/2027/players` response has `seasonId` 2026
  rows as well as 2027, so the `seasonId` filter in `PlayerPool` is what keeps seasons apart.
- **A past season's projection is what ESPN stored for it.** `projected_stats(seasons: [2025])` returns the
  2025-26 numbers as ESPN kept them, not a refreshed value (checked 2026-12-19: Sebastian Aho's goal
  projection was 33 for 2025-26 and 29 for 2026-27).
- **Football projection `GP` may be games remaining, not a full season (unverified).** Ameer Abdullah's
  2026 projection has `GP` 4 and kick-return yards 227; his actual 2026 line has `GP` 13 and 637. Hockey's
  projections carry a full-season `GP` (81). Check one player against ESPN's own page before relying on
  football totals as full-season numbers.
- **Player limit ignored:** `players.limit` in `X-Fantasy-Filter` returns the whole pool on this view
  (checked 2026-12-18: a limit of 2 returned 8,326 players).
- **No filter header means 50 players (#142, checked 2026-12-20).** With no `X-Fantasy-Filter`, ESPN
  sends only 50 players (fhl 2026 and 2027, ffl 2025). Any filter, even `{"players":{}}`, returns the
  whole pool (1,738, 8,327 and 2,876 players). `PlayerPool` sends `{"players":{}}`.

## Eligible slots and position limits (M4-13)

Checked 2026-12-20 against the public pools (`fhl/seasons/{2026,2027}/players`,
`ffl/seasons/2026/players`, no cookies), reading only IDs and slot lists.

- **Eligibility is per season.** Each player in a season's pool has `eligibleSlots`, lineup slot IDs
  (`ESPN::Read::LineupSlots`). `PlayerStats#eligible_slots` reads them from the same payload as
  the stats, sorted by slot ID. Eligibility changes between seasons (166 hockey players' C/LW/RW/D/G
  eligibility differs from 2024-25 to 2025-26), so ask for the season you are valuing.
- **Injury status is ESPN's label at the time of the request.** Each player in the pool can carry `injuryStatus` (`ACTIVE`, `DAY_TO_DAY`, `OUT`, `INJURY_RESERVE`, `SUSPENSION`, or none); `PlayerStats#injury_status` reads it for actual and projected lines. Past seasons return the label as ESPN holds it now, with no date, so it is not the status at that season's draft: use it for the live board, not to backtest.
- **Draft-time or end-of-season can't be told.** The payload has no date or history for `eligibleSlots`, so
  a past season's list may be what ESPN held at the end of that season, or later. Treat it as ESPN's
  final word for that season.
- **Position IDs differ from slot IDs.** `defaultPositionId` and the keys of a league's
  `settings.rosterSettings.positionLimits` are position IDs (`ESPN::Read::Positions`):
  - Hockey: 1 C, 2 LW, 3 RW, 4 D, 5 G (every player's `eligibleSlots` agrees: goalies are only slot 5).
  - Football: 1 QB, 2 RB, 3 WR, 4 TE, 5 K, 7 P, 9 DT, 10 DE, 11 LB, 12 CB, 13 S, 14 HC (team head
    coach), 15 TQB (team QB), 16 D/ST. Players with -1, 0, 17 or 18 also appear.
  - Football slots 1 (TQB) and 19 (HC) are where those team entries are eligible; they stay unnamed
    (`slot_1`, `slot_19`).
- **No limit is -1.** ESPN's default PPR settings send -1 for most positions and 0 for position 0
  (which no player has); both are left out of `:position_limits`. A 0 on a real position is kept as
  a limit of 0. **Unverified:** no league with a 0 on a real position has been seen, so whether ESPN
  means "none allowed" or "no limit" there is unknown. The default PPR limits are QB 4, RB 8, WR 8, TE 3, K 3, D/ST 3.

## Player IDs (M4-07)

`SportsIngest::ESPN::PlayerMap` resolves ESPN's `playerId` to the canonical ID (ADR 0038).

- **Hockey:** `proTeamId` maps through `Teams.find_by_source_id(:espn, …)`. `defaultPositionId`
  is read as 1 C, 2 LW, 3 RW, 4 D, 5 G, checked against the public pool's `eligibleSlots` (M4-13).
- **Football:** the ID maps through `Nflverse::IdMap#gsis_id(source: :espn, …)`.
- **Birth date (hockey only, #172):** ESPN has none. `PlayerMap#birth_date(player)` matches the
  player, then returns the NHL player's `Date`. It is `nil` if unmatched, the NHL has none, or the
  matched player isn't among the matcher's known players (an override can name one).
- **Not verified live:** the acceptance criterion (over 98% mapped automatically) needs a real
  league's rosters, which the offline specs don't have.

## NFL team list (M9-02)

The IDs, codes, names and colors in `Teams::Football::ROWS` were copied from
`https://site.api.espn.com/apis/site/v2/sports/football/nfl/teams?limit=50` on 2026-12-23 (public, no
cookies; Denver's colors are swapped, ADR 0167). The gem doesn't request it.

## An account's leagues (M4-11)

`SportsIngest::ESPN::Read::Leagues.new(game: :football).fetch(season: 2026)` returns
`[{league_id:, name:, size:}]` for the account in `SPORTS_INGEST_ESPN_SWID`.

- **Endpoint:** `https://fan.api.espn.com/apis/v2/fans/{SWID}?featureFlags=fantasy`, with the SWID
  percent-encoded in the path (`%7B…%7D`). Checked 2026-12-19 in a signed-in browser: 200, with the
  account's leagues under `preferences`. Challenge entries are also there, with another `type.id`.
  Third-party code reports that no cookie is needed; the client sends none.
- **Inferred:** ESPN's `gameId` for each sport. The code assumes football 1 and hockey 4: a
  football league open in the browser had gameId 1, and the NFL/NHL counts split 2/2 across the two
  IDs. Not checked against an ESPN document.
- **No team count:** the payload has none, so `size` comes from `LeagueSettings` for each league.
- **Secret:** the SWID is redacted from error messages and `HTTPError#url`. The raw cache file
  stores the response URL, which includes it (ADR 0134).

## Auth

Public leagues need none. Private leagues need the `espn_s2` and `SWID` cookies from a logged-in
browser, set through `SPORTS_INGEST_ESPN_S2` / `SPORTS_INGEST_ESPN_SWID` or `SportsIngest.configure`
(ADR 0010). They are secrets: redacted in `inspect` and logs, scrubbed from cassettes. The client
sends `Cookie: espn_s2=...; SWID=...` on every request when both are set, and none when either is
missing. `SWID` keeps its braces, `{...}`, as the browser shows it.

## Rate limits

None published. Keep calls few and cached; the player pool is large, so filter it.

## Known quirks

- **Cookies expire.** Auth failures on a league that worked before mean fresh `espn_s2` / `SWID`
  values are needed (`SportsIngest::AuthError`).
- **League IDs too big for ESPN's integer return `400`** (`Invalid parameter for 'leagueId'`),
  which surfaces as `SportsIngest::HTTPError`.
- **Unknown league IDs return `404`** with `{"messages":["Not Found"], ...}`; map to
  `SportsIngest::NotFound`.
- **Read-only.** Never call write endpoints; `ESPN::Write` is reserved behind an explicit opt-in
  (M4-08).
- The `lm-api-reads` host replaced the older `fantasy.espn.com/apis/v3` host for reads; if it
  moves again, record the date here.

## Terms of use

The API is undocumented and unsupported. ESPN's terms of use
(<https://disneytermsofuse.com/>) apply. Our reading: reading your own leagues for personal use
is fine; don't scrape other people's private leagues, don't share cookies, and don't hammer it.
