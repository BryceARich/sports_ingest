# 0123. Read in-game team stats from the NHL's right rail

- **Status:** Proposed
- **Date:** 2026-12-04
- **Issue:** #123

## Context

`nhl_scoreboard` rotates through a live game's team stats (hits, blocked shots, faceoffs,
giveaways, takeaways, penalty minutes, power play) on LED panels, reading every few seconds from
a Raspberry Pi, and may not call NHL endpoints itself. `/score` (ADR 0018) carries only shots on
goal. Three game center payloads could supply the rest, checked on 2026-12-04 against a live game:

| Payload | Size | Has |
|---|---|---|
| `/gamecenter/{id}/right-rail` | ~5 KB | `teamGameStats`: every stat asked for, already totalled per team; no missed shots |
| `/gamecenter/{id}/boxscore` | ~13 KB | per-player stats; team totals for score and shots only |
| `/gamecenter/{id}/play-by-play` | ~115 KB | every event, including `missed-shot` and `blocked-shot` |

## Decision

We will read `teamGameStats` from the right rail, with one request per game, in
`NHL.team_stats(game_id)`. It returns a `GameStats` with a `TeamGameStats` for `home` and `away`.

- The numbers are the NHL's own totals; we don't count events or add up players.
- Missed shots and shot attempts are left out, since the block doesn't have them.
- With no `teamGameStats` (before the game starts) every stat is `nil` and `GameStats#reported?`
  is `false`. A zero is a real zero.
- A block that lacks a category we read, or sends one in another shape, raises
  `SourceChangedError`. Categories we don't read are ignored.
- The default client keeps raw-cache entries fresh for `Scoreboard::TTL` (30 s), as scores and
  goals do. Nothing is saved to the processed cache: a live snapshot is stale at once.

## Alternatives considered

- **Add up the box score's players.** Gives hits and blocks, but team penalty minutes (bench
  penalties) and power-play opportunities aren't any player's, so totals could disagree with
  NHL.com.
- **Count play-by-play events.** The only way to get missed shots, but it is a download about
  twenty times the size on every poll, and our counting rules (blocked shots by which side,
  shootouts, rescinded events) would be a second opinion on numbers the NHL already totals.
- **Put the stats on `GameScore`.** `/score` doesn't have them, so every scoreboard read would
  cost one more request per live game.
- **`nil` for `home` and `away` before the game.** The caller would need a `nil` check before
  every field; always giving both sides, with `nil` fields, matches `GameScore`.

## Consequences

- An app showing one game polls two endpoints, `/score` and the right rail. They are cached
  separately, so shots can differ by a play between them.
- Missed shots or shot attempts, if wanted, need the play-by-play: another issue, with new fields
  on `TeamGameStats` and a schema version bump.
- The right rail has no game ID or state, so `GameStats#game_id` is the one asked for, and the
  game's state comes from `NHL.scores`.
- Only `FUT` was seen without the block. If the NHL sends zeros during warmups (`PRE`), they read
  as zeros; callers can check `GameScore#phase`.
