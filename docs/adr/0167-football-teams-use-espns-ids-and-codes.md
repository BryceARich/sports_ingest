# 0167. Football teams use ESPN's IDs and codes

- **Status:** Proposed
- **Date:** 2026-12-23
- **Issue:** #167

## Context

[ADR 0016](0016-bundled-team-table-in-core.md) put a hockey team table in core, with the NHL as
the canonical source. `Teams` lookups already take `sport:`, but football had no table, so NFL
games and players had no team to point at.

Two football sources name the teams. ESPN has numeric team IDs, codes, names and two colors per
team. nflverse has codes, conferences and divisions, and its codes differ from ESPN's for two
teams: Washington is `WAS` there and `WSH` at ESPN, and the Rams are listed as both `LA` and `LAR`.

Ten codes belong to a team in each sport: `BUF`, `CAR`, `CHI`, `DAL`, `DET`, `MIN`, `PHI`, `PIT`,
`SEA` and `WSH`. ESPN's numeric IDs overlap as well: 7 is the Carolina Hurricanes in hockey and
the Denver Broncos in football.

## Decision

We will add `SportsIngest::Teams::Football::ROWS`, with ESPN as the canonical source for football
teams (`Team::CANONICAL_SOURCES[:football]` is `:espn`), because live scores will come from ESPN.

- `id` and `tri_code` are ESPN's. `tri_code` keeps its name, although seven football codes have two
  letters (`GB`, `KC`, `LV`, `NE`, `NO`, `SF`, `TB`).
- Every row has nflverse's codes, including where they match ESPN's, so `source: :nflverse` works
  for all 32 teams. The Rams have both `LA` and `LAR`, because nflverse's team file lists both.
- `division` includes the conference (`"AFC West"`), as in nflverse's file, since `"West"` alone
  names two divisions.
- Colors are ESPN's, with Denver's two swapped. ESPN lists navy first, and the maintainer wants
  orange for the Broncos on the scoreboard.
- `:football` names the sport, as in `PlayerRef`, and its table holds the NFL, just as `:hockey`'s
  holds the NHL. Another league, such as college football, would need a league field, not rows here.
- Hockey stays the default sport, so existing callers don't change. Football lookups pass
  `sport: :football`.

## Alternatives considered

- **nflverse as the canonical source.** It would match the source of football's canonical player
  IDs ([ADR 0026](0026-canonical-id-scheme.md)), but every live game would need its teams
  translated from ESPN's IDs and codes.
- **Search both sports when `sport:` is omitted.** Shorter calls, but `DAL` and the other shared
  codes would be ambiguous, and hockey callers could start getting football teams.
- **Include the old codes `OAK`, `SD` and `STL`.** nflverse's team file still lists them, but the
  hockey table leaves out past teams too. Older seasons need their own answer for both sports.

## Consequences

- Any source can resolve an NFL team with `Teams.fetch(code, sport: :football)`.
- Canonical player and team IDs for football come from different sources: nflverse for players,
  ESPN for teams.
- `Identity::Matcher` now resolves football team codes through the table, so `WAS` and `WSH` count
  as the same team when matching players. It can't take the gem's own football players yet:
  `Nflverse::RosterEntry` has no `birth_date` and `Nflverse::Player` no `full_name`, so callers have to
  wrap them. That was so before this change.
- A spec compares the rows with a recorded ESPN team list (added with #168), so an edit that
  disagrees with ESPN fails. When a team moves, is renamed or changes colors, nothing fails until
  the fixture is re-recorded; someone has to edit its row.
