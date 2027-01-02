# 0188. College games reuse the NFL readers and models

- **Status:** Proposed
- **Date:** 2027-01-01
- **Issue:** #188

## Context

ESPN's college football responses have the NFL's shape. In captured overtime games, a play's running score
sometimes held a later score, so marking scores from the change in it (ADR 0169) gave one touchdown to the
wrong team and missed another.

## Decision

- `require "sports_ingest/ncaaf"` adds `NCAAF.scores` and `NCAAF.plays`, which return the NFL's models. It
  loads the NFL module too.
- `GameTeam` gains `name`, `rank` and `league`.
- College scores are marked from the summary's `scoringPlays`: its team, and its scoring type.
- Turnovers use the NFL's rules, with college's extra interception type and lower-case wording.
- `scores` asks for `groups=80` (FBS) and `limit=500`.

## Alternatives considered

- **`NFL.scores(league: :ncaaf)`.** College games from a module named NFL.
- **Copies of the models.** Consumers would need two of everything.

## Consequences

- A change to the NFL readers changes college too.
- College's running `home_score` and `away_score` on a play can be ahead of the play.
- The raw cache and errors name `:ncaaf`.
