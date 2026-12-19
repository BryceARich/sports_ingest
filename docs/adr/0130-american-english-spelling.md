# 0130. Use American English spelling across the repo

- **Status:** Accepted
- **Date:** 2026-12-19
- **Issue:** #130

## Context

The repo mixed British and American spellings: "defence" and "centre" appeared next to
"defense" and "center" from newer PRs, and "honour" sat beside the American code and docs. A
single house style makes the sweep and review simpler, and it matches the APIs and sources we
read, which are American. Some text is not ours to change: recorded cassettes and quoted upstream
strings must match what the source sent.

## Decision

American English is the house style for code, specs, docs, changelog fragments and ADRs. The
common cases to watch are defense, center, honor, license, behavior, normalize, organize and
color. The convention is written in [`CONTRIBUTING.md`](../../CONTRIBUTING.md#spelling).

Recorded cassettes and other captured upstream data keep their recorded text. Existing ADRs and
fragments were updated where the spelling was British; ADRs that are already accepted keep their
decision unchanged.

Identifiers are not respelled to avoid breaking callers. The NHL `CNCL` status maps to the
`:cancelled` symbol, and `:cancelled` stays because it is a public value and both spellings are
accepted in American English.

## Alternatives considered

- **Keep both spellings and accept either.** Rejected: reviewers would keep arguing about it, and
  the sweep could not give a clean result.
- **British English.** Rejected: the upstream APIs and the Ruby ecosystem's docs use American
  spelling.

## Consequences

- New text follows the Spelling section of `CONTRIBUTING.md`, and reviewers check it.
- Renaming public symbols to American spelling would be a breaking change, so it is out of scope.
