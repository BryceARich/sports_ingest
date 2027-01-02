# 0166. Give the NFL situation only when a down is waiting to be played

- **Status:** Proposed
- **Date:** 2026-12-24
- **Issue:** #166

## Context

A live capture showed that ESPN leaves values in `situation` that don't describe the game. After a
touchdown or field goal it has down -1 with a red zone flag still `true`. After an extra point it
has 1st and 10 at the kickoff spot, with possession naming the team that just scored. At halftime
it reports 0 timeouts for both teams, then 3.

## Decision

- A down counts only when it is 1 to 4 and ESPN also sends a `downDistanceText` that isn't blank.
- Without one, `possession`, `down`, `distance`, `yard_line`, `yards_to_endzone` and `red_zone` are
  `nil`. Timeouts are still read.
- On a kickoff ESPN sends a down, a spot and `downDistanceText` but no possession. The down and
  spot are kept; `possession` and `yards_to_endzone` are `nil`.
- At halftime the whole situation, timeouts included, is `nil`.
- Scores and clocks are not smoothed. A read that goes backwards is passed on as it is.

## Alternatives considered

- **Pass every value through.** Each board would have to learn these placeholders itself.
- **Go by `lastPlay.type`.** It needs a list of every play type, and a timeout after a score hides
  the score.
- **Hold the highest score seen.** A real correction, such as an overturned touchdown, would never
  show.

## Consequences

Between a score and the kickoff a board sees no possession. If ESPN renamed `downDistanceText`, the
situation would read as `nil` rather than raise.
