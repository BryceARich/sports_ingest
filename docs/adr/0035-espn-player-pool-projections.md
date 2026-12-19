# 0035. ESPN projected season totals: the same player pool, with the projection row

- **Status:** Proposed
- **Date:** 2026-12-19
- **Issue:** #35

## Context

Fantasy tools want ESPN's projections next to the actual totals (M4-03, ADR 0034). The player pool
(`kona_player_info`) carries them in the same `stats` array: a row with `statSourceId` 1 for each
season, next to the actual row (`statSourceId` 0). The actual and projected rows share their
`statSplitTypeId` 0 and `scoringPeriodId` 0 keys, so the selector only differs by stat source.

## Decision

- **`SportsIngest::ESPN::PlayerPool#projected_stats(seasons:, last:, limit:, offset:)`** returns
  `PlayerStats`, the same model as `actual_stats`. The stat lines are ESPN's projections, raw and
  unscored, like the actuals.
- **One request serves both.** The pool keeps each season's response, so calling `actual_stats` and
  `projected_stats` for the same season makes one ESPN request. Each kind of total is parsed from that
  response on first use.
- **Stat source is the only difference.** Both methods share the selector: `statSourceId` 0 (actual) or
  1 (projected), with `statSplitTypeId` 0 and `scoringPeriodId` 0.
- **Default is the current season alone** (`last: 1`), not the last three as for actuals. Projections
  are for the season ahead or in progress; past seasons' projections aren't what a fantasy tool asks for.
  `seasons:` or `last:` still widen it.
- **Processed cache** is keyed `espn/player_stats/<game>/<ESPN season ID>/projected`, next to `/actual`.

## Alternatives considered

- **A `stat_source:` keyword on `actual_stats`.** One method with a mode switch would hide the difference
  in the defaults (three seasons for actuals, one for projections) and make the return type depend on an
  argument. Two named methods over shared private code say what each returns.
- **Default projections to the last three seasons, as for actuals.** Three seasons of projections are
  mostly stale and cost nothing to skip. The current season is what a projections caller wants by default.
- **A second request for projections.** The same payload carries them, and the raw cache would not share
  two different URLs. One fetch per season is cheaper and keeps the two methods consistent.

## Consequences

- `PlayerStats` is unchanged (`schema_version` 1). A `PlayerStats` from `projected_stats` differs from one
  from `actual_stats` only by the values in `stats`.
- ESPN's projection rows are observed, not documented. Their stat IDs carry no names (ADR 0034), so the
  consumer applies scoring itself. `docs/sources/espn.md` records the date the shape was checked.
