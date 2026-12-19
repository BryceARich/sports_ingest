# 0134. List an account's ESPN leagues from the fan API, with the SWID redacted

- **Status:** Proposed
- **Date:** 2026-12-19
- **Issue:** #134

## Context

`draft_tools` needs the ESPN leagues an account belongs to, so the user can pick one. No
`lm-api-reads` endpoint lists an account's leagues: every one takes a league ID first. ESPN's own
fantasy pages get the list from `fan.api.espn.com/apis/v2/fans/{SWID}`, which a 2026-12-19 browser
check confirmed returns the account's leagues (200) with each league's ID under
`preferences[].metaData.entry.groups[0].groupId`.

The SWID is the account's secret, and it sits in the URL path, where errors and the raw cache can
see it.

## Decision

- **`SportsIngest::ESPN::Read::Leagues.new(game:).fetch(season:)`** calls the fan API with the SWID
  from `SPORTS_INGEST_ESPN_SWID` and `featureFlags=fantasy`, through the shared client and the raw
  cache. It returns `{league_id:, name:, size:}` for each fantasy league (`type.id` 9) in the
  requested game and season.
- **Size comes from `LeagueSettings`**, one request per league, because the fan payload has no team
  count.
- **The SWID is redacted from every error.** The percent-encoded and raw forms are replaced with
  `<SWID>` in error messages and in `HTTPError#url`, and the original error is not kept as `cause`.
  Parse errors are redacted too, since a body that isn't JSON can carry the SWID in its snippet.
- **`GAME_IDS`** maps `:football` to ESPN gameId 1 and `:hockey` to 4. This is inferred, not
  documented: a football league open in the browser had gameId 1, and the NFL/NHL counts split 2/2
  across gameIds 1 and 4.

## Alternatives considered

- **Send the SWID as a cookie instead of in the path.** The endpoint takes it in the path, and
  third-party code reports that no cookie is needed. Cookies would add a second credential for no
  gain.
- **Use only `lm-api-reads` views.** Checked: no view on the per-league or per-season endpoints
  lists an account's leagues.
- **Accept the SWID in logs and redact only in the cache keys.** The acceptance criteria forbid it in
  errors too, and `HTTPError#url` is public.

## Consequences

- The fan API is undocumented, and its shape comes from third-party code and one browser check. A
  synthetic fixture (`spec/fixtures/espn/fan_leagues.json`) covers the parser; the live shape is
  unverified until a recorded cassette exists.
- The raw cache stores each response's URL, which includes the SWID, in the cache file on disk. The
  cache key is a digest, so keys and logs don't carry it. Redacting the stored URL would mean
  changing `Cache::Raw`, a separate decision.
- Private leagues may need the `espn_s2` cookie for settings; the fan request itself sends none.
