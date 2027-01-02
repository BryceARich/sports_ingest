# 0136. Read player hits, blocks, giveaways and takeaways from skater/realtime

- **Status:** Proposed
- **Date:** 2026-12-20
- **Issue:** #136

## Context

The adapter had hits and blocked shots for a team in one game (ADR 0123) but no player-level
line carried them. Two sources were checked on 2026-12-20:

| Source | Has |
|---|---|
| `/player/{id}/landing` | `hits` and `blockedShots` only inside `awards[].seasons[]` (a few seasons, for award winners); `seasonTotals` rows have neither, so it can't fill `StatLine` |
| stats API `skater/realtime` | one row per player per season and game type: `hits`, `blockedShots`, `giveaways`, `takeaways`, plus missed shots and shot attempts; same query shape and paging as `skater/summary` (#144) |

## Decision

We will read `skater/realtime` in `NHL::SeasonStats#skaters(realtime: true)` and merge `hits`, `blocked_shots`,
`giveaways` and `takeaways` into the `StatLine` of each `skater/summary` row, matched by player ID.

- The fields are season-scoped: each row is one season and game type, checked against a recording.
- The processed cache keeps the two reads apart: `<game type>` without these fields, `<game type>-realtime` with them (#159).
- `realtime` is off by default: the second table doubles the requests, so existing callers stay at one table and those fields are `nil` until asked for.
- A player missing from the realtime table keeps `nil`; a zero is a real zero.
- A realtime row that isn't an object raises `SourceChangedError`.
- Goalies don't read `skater/realtime`.
- Missed shots are in the same payload but not mapped: not asked for, and `StatLine` has no home
  for them yet.

## Alternatives considered

- **Landing season totals.** They don't carry the fields (see the table).
- **Separate `Realtime` reader.** Callers would join two tables by hand for every skater total.
- **Always fetch both.** Simpler, but doubles the first-run requests for callers that only want
  points; chosen first, then made opt-in on review.

## Consequences

- With `realtime: true`, skater season reads cost about twice as many requests the first time; the raw cache serves repeats. A caller who forgets the flag sees `nil`.
- `PlayerDetails#seasons` and career lines still have `nil` for these fields.
- Per-game hits and blocks (`GameLogEntry`) aren't covered: `skater/realtime` with `isGame=true`
  could supply them, as a follow-up.
