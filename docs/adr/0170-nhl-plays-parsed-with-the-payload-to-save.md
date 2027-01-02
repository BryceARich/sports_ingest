# 0170. NHL plays parsed, with the payload to save

- **Status:** Accepted
- **Date:** 2026-12-29
- **Issue:** #170

## Context

The scoreboard saves finished games and replays them later, and built the play-by-play path itself. It
needs a public method, shaped like `NFL.plays` (ADR 0169), and a way to read a saved game back.

## Decision

- `NHL.plays(game_id)` returns every play as an `NHL::Play`: ID (`eventId`), order, period, clock, type,
  team, side, scorer and the score after it.
- `NHL.play_by_play(game_id)` returns the NHL's payload. That is what a consumer saves, and
  `NHL::Plays.parse` reads it, fresh or saved, into the same plays.
- Assumed, not yet seen live: a corrected play keeps its `eventId`, so it is the same play, and an overturned
  goal leaves the list.
- `NHL.goals` and `GoalEvents` stay as they are.

## Alternatives considered

- **Save the parsed plays.** Smaller, but the scoreboard also counts stats and reads who is on the ice
  from fields a play model doesn't carry, and every new field would mean fetching old games again.
- **Return only the payload.** The consumer would go on reading the NHL's field names for the basics.

## Consequences

- A consumer that reads other payload fields still depends on the NHL's shape for those.
