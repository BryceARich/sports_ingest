# College football (ESPN)

- **Last verified:** 2027-01-01: the two team responses below, by hand with `curl`.

The team table (`Teams`, `league: :ncaaf`, [ADR 0187](../adr/0187-college-football-is-a-league-of-its-own.md))
comes from two public responses under `https://site.api.espn.com/apis`, read on 2027-01-01:

| Path | Gives |
|---|---|
| `site/v2/sports/football/college-football/teams?limit=1000` | every team ESPN knows (763, FBS or not): ID, codes, names, colors |
| `v2/sports/football/college-football/standings?group=80` | the FBS conferences and who is in each (138 teams in 2026) |

The first has no conference and the second no colors, so they're joined on the team ID. The Sun Belt's
teams are under its two divisions, not the conference itself. A trimmed copy of both is the fixture
`spec/fixtures/nfl/college_teams.json`.

## Terms of use

As for the [NFL](nfl.md#terms-of-use): ESPN's site API is undocumented and unsupported. Read lightly and don't
redistribute.
