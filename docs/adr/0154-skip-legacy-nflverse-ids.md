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

- **Accept the format as canonical:** keeps those players, but changes ADR 0026 for rows that are nearly all
  long retired. It can still be done later without undoing this.

## Consequences

The few legacy rows with a recent season aren't in the players table or the ID map.
