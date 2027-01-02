# Picking back up

Start here after time away. Update this file at the end of every milestone. Setup, commands and
the file map are in [`SETUP.md`](SETUP.md).

_Last updated: 2027-01-02._

## Current status

| Milestone | State |
|---|---|
| M0 Documentation & conventions | **done** |
| M1 Foundation | built; follow-ups from the 2026-12-22 audit are open (#157, #158, #161, #162) |
| M2 NHL adapter | built through M2-16; open: games per season (#141), cache and stale-data fixes (#159, #160), penalty detail (#184, #186) |
| M3 Player identity | **done** |
| M4 ESPN Fantasy | **done** (read only); the draft order request (#171) is open |
| M5 nflverse | built; three fixes are open (#154, #155, #156) |
| M6 Advanced hockey | skater, goalie and projection GAR imports done; PuckPedia is ruled out (ADR 0052), so #47 to #51 need rescoping |
| M7, M8 Later | not started |
| M9 NFL live games | in progress: #166, #181, #185, #187, #188 are open |

## Next issues to take

`script/claude/ready-issues` lists every issue whose blockers have merged, in build order. At the
time of writing most open bugs and requests have a pull request waiting for review, and **M1-18**
(#161, shared helpers) is the next one ready; take it after those merge, since it touches the same
files.

All issues and their order are on GitHub: <https://github.com/BryceARich/sports_ingest/issues>.
The `[Mx-yy]` prefix in each title is the build order.

## Known gotchas

- **The crosswalk stores matches, not unmatched results, and it outlives rule changes.** After you
  change name keys or matcher tiers, call `Crosswalk#clear` (or delete `<cache_dir>/crosswalk/`) so
  old links don't stick. Overrides are never stored, so edits to the overrides file apply at once
  (ADR 0031).
- **Claude sessions: run Ruby through `script/claude/run`.** The desktop app's shell doesn't
  activate mise, so `ruby` is macOS's 2.6. `script/claude/run bundle exec rspec` (or any command)
  uses the `.ruby-version` Ruby and a UTF-8 locale. Specs, rake and `script/claude/*` read files as
  UTF-8 whatever the locale.
- **CI runs on macOS (Intel) and Ubuntu (ARM64)** (`.github/workflows/ci.yml`) and reads
  `.ruby-version`, so bumping Ruby there bumps CI too. A new Ruby can take a few days to appear in
  `ruby/setup-ruby`; bump `.ruby-version` only once CI is green with it.
- **Licensed data:** EH and PuckPedia files must never be committed, including derived caches and
  snapshots. Fixtures use invented values, in `spec/fixtures/advanced_hockey/`, the one folder the
  guard allows. The pre-commit hook needs `bin/setup` once per clone; CI checks every PR. See `CLAUDE.md`.
- **ESPN cookies expire.** If ESPN calls start failing with auth errors, copy fresh `espn_s2` and
  `SWID` values from a logged-in browser.
- **NHL APIs are undocumented** and change between seasons. Re-record fixtures and update
  `docs/sources/nhl.md` with the date you verified them. Each adapter issue adds the endpoints it
  uses to its source note (`docs/sources/README.md`).
- **Parallel PRs:** don't edit `CHANGELOG.md` or the ADR index table, and don't take "the next
  free" ADR number. Add `changelog.d/<issue>.md` and name ADRs after the issue (ADR 0072).
  "Unreleased" in `CHANGELOG.md` looks stale between releases; `rake changelog:preview` shows
  what's pending.
- **Specs must stay offline.** If a spec needs the network, the fixture is missing; record it,
  don't allow the request. Cassettes replay only (record mode `none`) unless
  `SPORTS_INGEST_RECORD` is set, and never in CI. Read the cassette diff before committing: cookies
  and the configured ESPN values are scrubbed, but a source could echo something else (ADR 0013).
- **`certificate verify failed` when recording.** A mise Ruby built against Homebrew's `openssl@4`
  looks for a CA bundle that doesn't exist. Run with `SSL_CERT_FILE=/etc/ssl/cert.pem` (macOS).
