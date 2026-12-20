# 0137. Read past ESPN league settings and rosters from the league, falling back to leagueHistory

- **Status:** Proposed
- **Date:** 2026-12-20
- **Issue:** #137

## Context

`draft_tools` wants a past season's league settings and rosters (a 2025-26 draft review) for any
league the user's cookies can see. `LeagueSettings#fetch` and `Rosters#fetch` already take
`season:`, but read only `/seasons/{year}/segments/0/leagues/{id}`. ADR 0036 says ESPN doesn't
keep every past season there and reads past drafts from `/leagueHistory/{id}?seasonId=`.

A live check on 2026-12-20 (two hockey and two football leagues, read-only, `mSettings` + `mTeam`
+ `mRoster`) showed which endpoint serves what:

| Season | League endpoint | `leagueHistory` |
|---|---|---|
| current (`fhl` 2027, `ffl` 2026) | 200 | **404** |
| past, 2018 on, league played it | 200 (one football league: **401** for 2025) | 200, a one-entry array |
| past, before 2018, league played it | **404** | 200 |
| a season the league didn't play | 404 | 404 |

Where both answer, `LeagueSettings#parse` gives the same Hash for both, and `Rosters#parse` gives
the same teams, players and lineup slots. Two differences: `leagueHistory` sends
`acquisitionType: null` for every roster entry (the league endpoint sends `DRAFT`, `ADD`, ...),
and its `scoringPeriodId` is one lower. Both are end-of-season rosters, not draft-day rosters.
Community clients (ffscrapr, espn-api) switch on `season < 2018`, and fflr reports that since
August 2025 `leagueHistory` needs the `espn_s2` cookie.

## Decision

- **`fetch` keeps its signature and falls back.** `LeagueSettings#fetch(league_id, season:)` and
  `Rosters#fetch(league_id, season:)` read the league endpoint first. If it answers `NotFound` or
  `AuthError`, they read `leagueHistory/{id}?seasonId={season}` with the same views and take the
  entry whose `seasonId` equals `season`. Callers never pick an endpoint.
- **One place does the fallback:** a `Client` method (for example `league(..., history: true)`)
  that returns the payload and the response it came from, so `Rosters` keeps writing the
  response's `fetched_at` to the processed cache. `Drafts` is left as it is.
- **A season neither endpoint has is `NotFound`:** if `leagueHistory` also 404s or has no matching entry,
  raise `NotFound` with a message such as `ESPN hockey league 12345 has no season 2017`, naming
  the league, game and ESPN season ID, so an app can say "no history for this season". If the
  league endpoint said `AuthError` and history says `NotFound`, raise the `AuthError`: the
  cookies, not the season, are the likelier cause.
- **Same shapes, same cache key.** Settings stay the ADR 0033 Hash and rosters stay
  `Array<FantasyTeam>`, cached under the same `espn/<game>/leagues/<id>/<season>/teams` key
  whichever endpoint answered. A history roster's `acquisition_type` is `nil`, documented as such.
- **Season IDs stay ESPN's** (ADR 0032): `fhl` 2026 is 2025-26, `ffl` 2025 is the 2025 season.
- **Secrets:** errors and cache keys carry the league ID, game and season only. The client already
  keeps cookies out of URLs, errors and logs; specs use invented leagues and check that no cookie
  value appears in a result or error.

## Alternatives considered

- **Switch on the year (`season < 2018` reads history),** as community clients do. One request
  every time, but the 2018 cutoff is ESPN's undocumented behavior, and it misses the league whose
  2025 season answered 401 on the league endpoint and 200 on `leagueHistory`.
- **Read past seasons from `leagueHistory` first.** History 404s on the current season, so this
  needs the current season from another request, and it loses `acquisitionType` for seasons the
  league endpoint serves fully.
- **A separate `history` method,** as `Drafts#history` is. It makes every caller know ESPN's cutoff
  and retry, which is the thing the issue asks the gem to hide.
- **Fall back on every error.** A timeout or 5xx isn't a missing season; retrying another endpoint
  would hide an outage and double the requests.
