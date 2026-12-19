# 0052. Automated access to licensed sources (EH, PuckPedia, CapWages)

- **Status:** Accepted
- **Date:** 2026-12-19
- **Issue:** #52

## Context

Evolving-Hockey (EH) and PuckPedia data are licensed to the user personally
([ADR 0005](0005-licensed-data-never-committed.md)). Input so far is files the user exports by hand.
M6-09 asked whether the gem may download them automatically instead.

Terms checked:

- **PuckPedia:** `robots.txt` disallows `/players/api`, `/api/` and `/data/`, and the terms ban
  automated access, copying by automatic means or manual process, and extraction by
  network-monitoring software. Checked 2026-11-22 (see issue #52).
- **Evolving-Hockey** (<https://evolving-hockey.com/terms-of-use/>, read 2026-12-19; the page has no
  effective date and reserves the right to change the terms at any time):
  - Bots, spiders and other automatic means to copy any part of the site are prohibited, as is any
    load that is "disproportionately large". Bulk downloading is covered by the same clause.
  - Data is licensed "only for your personal use". No commercial license is granted, and the page
    does not mention software, apps or APIs.
  - Redistribution is prohibited, except that statistical models you create may be shared with a
    link back to the site and a citation of it as the source.
  - Mirroring the site, or deep-linking into it, needs written permission.
  - The page grants no API or data-feed license.
- **CapWages:** an API with a key, under terms that limit bulk download and redistribution. The
  maintainer has contacted CapWages and has not yet been approved to use it. This is exploratory
  and out of scope here.

## Decision

We will:

- **Not fetch EH or PuckPedia data automatically.** No crawler, scraper, downloader or API client
  for either site is added, and none is planned under this milestone.
- **PuckPedia is not an eligible source at this time.** The gem adds no PuckPedia import, parser,
  fixture or column layout. Revisit only by a new ADR.
- **Keep EH as manual export, personal use only.** The user exports tables by hand and loads them
  through the existing importers (ADR 0044). Derived output that leaves the user's machine follows
  EH's terms: cite Evolving-Hockey and link back to the site, and share statistical models only, not
  the data itself. The gem does not ship EH data, and no public package or app bundles it.
- **Keep CapWages out of this decision.** Any CapWages client, key handling or import is a separate
  issue, to be opened and decided once CapWages approves access. Nothing in this ADR authorizes it.

## Consequences

- No code change. The existing manual-export path (ADR 0005, ADR 0044, M6-02, M6-03) is what this
  decision keeps.
- Any future request for automatic EH download, a PuckPedia source, or CapWages access needs its
  own ADR and a check of the terms at that time, because EH reserves the right to change its terms.
- The EH terms reading is a reading for this project, not legal advice. Permission for automated
  access would have to come from Evolving Hockey LLC.
