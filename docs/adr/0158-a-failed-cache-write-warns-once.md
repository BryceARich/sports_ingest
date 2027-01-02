# 0158. A failed cache write warns once and keeps the response

- **Status:** Proposed
- **Date:** 2027-01-02
- **Issue:** #158

## Context

The raw cache (ADR 0009) wrote before returning, so a full disk turned a request that had succeeded into an
error. A cache file that couldn't be read leaked a system error, against ADR 0012.

## Decision

- `Cache::Raw#get` returns the response when saving fails, and `Cache::Processed#write` returns the entry, so
  adapters such as `NHL.player` keep their result. Each warns on stderr once per process.
- A failed clean-up has its own warning. A file the clean-up can't read is skipped.
- An entry the raw cache can't read is a miss.
- `DiskStore#read` raises `SportsIngest::Error` for a file the system won't let it read, so the processed
  cache says so rather than looking empty.

## Alternatives

- **Warn on every failure:** a scoreboard polling every few seconds would fill its journal.
- **Raise:** loses a good response, which is the bug.
- **`DiskStore#read` returns `nil`:** hides a permissions problem from consumers of the processed cache.

## Consequences

On a full disk every call goes to the source again, at the client's rate limit.
