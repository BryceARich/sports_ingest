# 0169. NFL plays are marked from the score change and the final ruling

- **Status:** Proposed
- **Date:** 2026-12-23
- **Issue:** #169

## Context

Consumers react to scores and turnovers. ESPN's summary has a play type on each play, but we have
seen only some of the type IDs (no safety and no turnover returned for a touchdown), extra points
and two-point tries are inside the touchdown play, `isTurnover` was false on a muffed punt the
kicking team recovered, and an overturned play's text holds both rulings.

## Decision

- `NFL.plays(game_id)` returns every play, each with `marks` (kind, credited team, player).
- Scores are marked from how much the score changed on a scoring play, not from the type.
- Turnovers are marked from the interception and fumble-lost types, plus a kick the kicking team
  recovers, reading only the text after the last reversal.
- Play IDs are ESPN's. A live play can gain a mark on a later read (a two-point try), so consumers
  should remember (play ID, kind), not the play ID alone.

## Alternatives

- **Map play type IDs only:** would miss unseen types and can't see a two-point try.
- **A separate event list:** consumers would still need plays for replays and timeouts.

## Consequences

Built from finished games only (#166 is still open). Whether a live summary holds the drive in
progress under `drives.current`, and how soon a play appears, are assumed.
