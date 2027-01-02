# 0168. Read NFL live scores from ESPN's site API as their own source

- **Status:** Proposed
- **Date:** 2026-12-23
- **Issue:** #168

## Context

A live NFL board needs the week's scores and where each game stands. The gem already reads ESPN
Fantasy, which holds private-league cookies, and ESPN's public site API has a scoreboard. No game
was live when this was built.

## Decision

- A separate source, `sports_ingest/nfl`, with its own client that has no cookie code. It shares
  only core with `sports_ingest/espn`.
- `NFL.scores` makes one request to `/scoreboard` and returns a flat `NFL::GameScore`. The raw
  cache keeps it 5 seconds, under the shortest poll interval.
- `phase` comes from the status state, then the name. An unknown name in state `in` stays live and
  warns, so a board keeps polling. An unfinished game in state `post` is `:unknown`.
- Situation fields are read leniently (absent or out of range is `nil`) and strictly typed (a
  changed type raises `SourceChangedError`). They are dropped unless the game is live.
- `yards_to_endzone` is derived from `yardLine` and `possession`.

## Alternatives considered

- **A module under `ESPN`.** Loading it would pull in Fantasy code, next to the cookie handling.
- **The per-game summary.** It has drives and plays but no timeouts or red zone flag, and costs a
  request per game.
- **Wait for a live capture.** It would hold up the board; the unconfirmed fields are listed in
  `docs/sources/nfl.md` to check later.

## Consequences

The names and meanings of the in-game fields are unverified until a live game is captured, and the
specs for live states use invented payloads.

**Since (#166):** a game has now been captured live, which confirmed those names and `yardLine`.
It also showed a score drop by 3 for one read at halftime. `NFL.scores` reports what ESPN says, so
consumers that react to score changes must expect a decrease.
