# 0038. Map ESPN players to canonical IDs: the matcher for hockey, the nflverse table for football

- **Status:** Proposed
- **Date:** 2026-12-19
- **Issue:** #38

## Context

ESPN Fantasy numbers players its own way (`playerId`), and its stats and roster records (ADR 0034,
ADR 0037) carry only that ID, a name, the real team (`proTeamId`) and a position number. Every
canonical ID is the authoritative source's ID: the NHL's for hockey (ADR 0026), nflverse's GSIS ID
for football. Two different mechanisms are already built for the two sports:

- For hockey, ESPN's ID appears on no NHL record, so the player has to be matched by name, position
  and team. The tiered matcher does that (ADR 0028).
- For football, nflverse's `players` release carries ESPN's ID beside the GSIS ID, so a lookup
  does it exactly (ADR 0043).

## Decision

- **`ESPN::PlayerMap`** takes one ESPN record (`PlayerStats`, `RosterEntry`) and returns an
  `Identity::Match`. A matched result carries a `PlayerRef` with ESPN's ID in `source_ids[:espn]`.
- **Hockey** runs `Identity::Matcher#match` with source `:espn`, the name, the team from
  `Teams.find_by_source_id(:espn, proTeamId)` (`nil` for a free agent or an unknown ID), and the
  position from ESPN's `defaultPositionId`. The matcher is built by the caller from known NHL
  players, normally every team's roster, so tier 4 can trust the pool holds every namesake.
- **Football** looks up `Nflverse::IdMap#gsis_id(source: :espn, id:)` and reports reason
  `:source_id` (confidence `:exact`) on a hit.
- **Unmatched records** come back as `:no_match` with a `detail` saying why. A shared ESPN ID in the
  nflverse table, and an ID it doesn't list, both give `nil` from `gsis_id`, so they share that
  reason, and the detail says both.
- **Dependencies:** the map takes the matcher or table as an argument. It doesn't load nflverse or
  the NHL, so `require "sports_ingest/espn"` stays free of other sources.
- **Position numbers** for hockey: 1 C, 2 LW, 3 RW, 4 D, 5 G. The matcher only compares forward,
  defence and goalie, so the forward spellings don't need to be exact.

## Alternatives considered

- **Match football by name too.** Rejected: the nflverse table gives an exact join, and a name match
  would be a guess where a join is available.
- **Use the ESPN ID as the canonical ID.** Rejected: the canonical ID is the authoritative source's
  (ADR 0026), and ESPN IDs aren't stable across sports.
- **Have the map load the NHL rosters or the nflverse table itself.** Rejected: that would load
  those sources with ESPN, against the rule that each source loads separately. The caller builds
  the matcher or table and passes it in.
- **Return the first GSIS ID for a shared ESPN ID.** Rejected, for the reason ADR 0043 gives: a
  silent wrong player is worse than none.
- **Store matches in the crosswalk here.** Not in this change: the crosswalk (ADR 0031) is a
  separate layer a caller wraps around the map when it wants persistence.

## Consequences

- Hockey match quality depends on the NHL roster snapshot the caller passes. A past season's
  roster (ADR 0022) can miss players who left before the snapshot, and those come back `:no_match`
  or `:ambiguous`, not a wrong player.
- Free agents (`proTeamId` 0) match only on name, and only when the name is unique among the known
  players, because tier 3 needs a team.
- The ESPN position numbers are not yet checked against a live payload. A wrong number can make
  tier 3 pick the wrong namesake on the same team (a defenceman and a forward share a name), so
  the first live run should check a known pair before the numbers are trusted.
- The acceptance criterion (over 98% of rostered players mapped automatically) is measured against
  live rosters, which this change's offline specs can't do. Run it against a real league before
  relying on it.
