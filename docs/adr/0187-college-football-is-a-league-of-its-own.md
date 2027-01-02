# 0187. College football is a league of its own in `Teams`

- **Status:** Proposed
- **Date:** 2027-01-01
- **Issue:** #187

## Context

scoreboard is adding college football for all FBS teams.
[ADR 0167](0167-football-teams-use-espns-ids-and-codes.md) kept `:football`'s table to the NFL and said
another league would need a league field. College codes and ESPN IDs overlap the NFL's.

## Decision

- `Teams` lookups take `league:`, which defaults to the sport's pro league. `league: :ncaaf` with
  `sport: :football` reads `Teams::CollegeFootball::ROWS`. Each `Team` says its `league`.
- The rows are ESPN's: IDs, codes, names, colors and conferences, colors unchanged.
- `Team` gains `short_name`, and `division` is `nil` where a college conference has none.

## Alternatives considered

- **A new sport, `:college_football`.** `sport` also keys player IDs and matching, where college
  football is the same sport.
- **Add the rows to the football table.** Codes and IDs would collide, and `all(sport: :football)`
  would grow from 32 teams to 170.

## Consequences

- Existing callers don't change.
- Only FBS teams are in the table; an FCS opponent isn't found.
- Realignment changes conferences each year. The spec compares the rows with a saved ESPN response, so
  nothing fails until someone records it again.
