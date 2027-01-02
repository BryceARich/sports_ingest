# 0185. Read NFL penalty flags from the play text

- **Status:** Proposed
- **Date:** 2027-01-02
- **Issue:** #185 (M9-06)

## Context

ESPN's summary plays carry a `penalty` field with yards, a type and a status. It holds one flag per play,
names no team, and its yards disagreed with the play text on some plays. A stoppage's net yards needs
every flag and whose it was. The text has each one: `PENALTY on NYJ-K.Enagbare, Defensive Holding, ...`.

## Decision

- Read every flag from the text, and don't read the `penalty` field. `yards` is what the text says was
  enforced.
- After a review, read only the ruling that stands, as the marks do. A flag that stood is written again
  there; one written only in the overturned ruling is left out.
- A flag whose words don't match is kept with its `text` and nothing else, and never raises.
- `infraction` is the name in the text as a key (`offensive-holding`), so a new one passes through.

## Alternatives

- **The `penalty` field:** simpler, but misses second flags and the team.
- **Both, merged:** two sources that can disagree, with no rule for which flag the field describes.

## Consequences

- College play text is written differently and is not read, so a college play has no flags.
- A change in ESPN's wording shows up as unread flags, not as an error.
