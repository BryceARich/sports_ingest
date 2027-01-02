# 0154. Skip nflverse's legacy player IDs

- **Status:** Proposed
- **Date:** 2027-01-02
- **Issue:** #154

## Context

On 2027-01-02, 6,069 of the 26,515 rows in nflverse's `players.csv` had a `gsis_id` such as `ABB498348`.
A canonical football ID is `NN-NNNNNNN` (ADR 0026), so one such row stopped the whole table, and the ID map
handed the player matcher IDs it refused.

## Decision

The players reader and the ID map both skip rows with a legacy ID. An ESPN player who maps only to one comes
back unmatched. A `gsis_id` of any third shape is still a changed source.

## Alternatives

- **Accept the format as canonical:** keeps those players, but changes ADR 0026 for rows that are mostly
  long retired. It can still be done later without undoing this.

## Consequences

Current players can be missing. Legacy IDs aren't only old ones: two 2026 rookies had one on 2027-01-02
(`BOR382354` and `HEN032810`), so they are in neither the players table nor the ID map, and their ESPN records
come back unmatched until nflverse gives them a canonical ID.
