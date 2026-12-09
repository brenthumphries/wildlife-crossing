---
title: "Build Review - Next Build (2026-11-09)"
date: 2026-11-09
tags: [build, review, planning]
status: active
---

> Weekly plan: what must be done to produce the next working build, and who
> does each piece. Routed plan: [`docs/plan/week.json`](../../docs/plan/week.json).

> [!info] Snapshot
> Measured against **`f33dfa9`** (*Merge pull request #116 from
> brenthumphries/docs/att-82-point-section-6-at-adr-0022*, 2026-11-07T12:49:42-06:00)
> on `main`, via `docs/plan/facts.json` written 2026-11-09 and
> `docs/plan/github-state.json` read 2026-11-09T17:22:58+00:00 via curl
> (unauthenticated; no `gh` in the Cowork VM). Suite as stated in
> `docs/testing-setup.md` and checked by CI: **44 scripts / 688 tests / 7,800
> asserts** (unchanged since 2026-11-02). Latest run on `main`: **success** on
> `f33dfa9` at 2026-11-07T18:49:44Z. Previous plan: [[2026-11-02-next-build]].

> [!success] Amendment 2026-12-08 — **B9 is closed: v0.2.0 is published and is the latest release.**
> Tag `v0.2.0` is on `f80af58`. The macOS `.dmg` is signed, notarized (submission `d82cadc6-a69c-4da4-8279-e2b2616a9c7a`, Accepted) and stapled with the licence notices inside; the Windows and Linux builds and a GPG-signed `SHA256SUMS.txt` are attached. `binary-check.yml` run 48206149611 passes on the published Windows and Linux binaries, and A8 passes on a clean Mac. D7 is done (#149), and the version fields read 0.2.0 (#148). Still open: D8, D9, Q2, D4, V5. Not verified: the Continue path with a v0.1.0 save, the exact window floor size. The signing runbook needs two fixes found during the cut. See [[../daily-logs/2026-12-08]].

> [!success] Amendment 2026-11-23 — **V19 passes; D7 is drafted.**
> Brent walked V19 windowed at 100% and 175% on `main` at `9e856fa` with no failures, so the fix list is empty. CI on `main` at `9e856fa` is green, including the Windows smoke test. The v0.2.0 release notes are drafted (`docs/release-notes/v0.2.0.md`, date and Downloads still to set at the cut), and the baseline and window decision is recorded in `docs/roadmap.md`. D8 is not done. Still open: B9, D8, D9, Q2, D4, V5. Not verified: loading a v0.1.0 save, the exact window floor size, the Mac and Linux boot. See [[../daily-logs/2026-11-23]].

> [!success] Amendment 2026-11-22 — **V15 and the V18 recheck pass; Q10 is called and the feature freeze starts 2026-11-22.**
> The V15 re-walk (ATT-149) passed windowed on `main` at `04340b8`: 175%, 150%, 125% on every screen, the title menu at 100% to 150%, the window floor (by eye), and the default window at a scaled 1024x663. Three 175% defects found on the way were fixed and merged as #140, #141 and #142 (ATT-185, ATT-184, ATT-186). The V18 recheck (ATT-171) passes at 175% with fresh settings. Only fixes merge from here. Still open: V19, D8, D7, B9, D9, Q2, D4, V5. Not verified: the exact window-floor size. See [[../daily-logs/2026-11-22]].

> [!success] Amendment 2026-11-18 — **V16, V17, V18, D6, Q11, Q12 and Q13 are closed; the freeze list is merged.**
> Rows 1, 2, 4, 5, 6, 7 and 16 of the §3 table are done. V16 and V18 were walked windowed (2026-11-11, 2026-11-12), V17 on 2026-11-15; D6 merged as #119. Q11 kept the pick radius at 1, Q12 needs no change for v0.2.0 (Bow Valley has no river tiles), Q13 keeps the milestone track top-left with no click-through. Q10 is decided as a rule, not yet called: the freeze starts when the freeze list is merged and the V15 and V18 re-walks pass; the list is merged (#125 to #138, 14 items), the start date is still to be written. V15 was walked on 2026-11-11 and failed; its re-walk is partly done (ATT-149). `week.json` is not edited midweek and still lists them as open. Still open: V15, Q10, V19, D8, D7, B9, D9, Q2, D4, V5. See [[../daily-logs/2026-11-18]].

## 1. Readiness

**Build case: next.** v0.1.0 is published and CI is green on the measured SHA.
No item with `blocker: true` is open, so by the skill's rule the verdict is
ready. That is still the narrow kind of ready: nothing stands in the way of a
release, and v0.2.0 is not cut. The week moved one step: D10 merged (#116), so
the docs now point at ADR 0022. No daily log is newer than 2026-10-30, so
nothing records any of the windowed walks (V15 to V18) as done, and the plan
holds no code item. The path to v0.2.0 is unchanged and sits with Brent:
walk V16 first, then V15, V18 and V17, decide Q10, run V19, then D7 and B9.
Phase 5 stays held behind the cultural-advisor review.

**Verdict: ready** - open blockers: none.

## 2. What changed since 2026-11-02

- **Landed:** #115 (last week's plan, with the crossing-selection test names)
  and #116 (D10, ATT-82). From `recent_merged_pulls`.
- **Closed:** D10 (merged pull request on its branch). Every other carried
  item stays open: no merged pull request or log names it.
- **New facts:** nothing. Open pull requests: 0. No ruleset drift.
- **Decisions:** none logged since 2026-10-30.
- **New items:** none.
- **Changed:** nothing in the routing. Dependencies are as last week.

## 3. This week

| # | Id | Item | Lane | Model / mode | Size | Depends on |
|---|----|------|------|--------------|------|------------|
| 1 | V16 | Walk the Phase 2 completion features windowed | mac | human | S | none open |
| 2 | D6 | Record Phase 2 completion in the roadmap and the test plan | docs | sonnet / auto | S | V16 |
| 3 | V15 | Walk the text sizes windowed and tune the constants | mac | human | S | none open |
| 4 | V18 | Walk the first-play loop as a new player | mac | human | S | none open |
| 5 | V17 | Walk the seasons windowed | mac | human | S | none open |
| 6 | Q12 | Decide whether flooded banks next to a crossing stay lethal | decision | human | S | V17 |
| 7 | Q13 | Decide where the milestone track sits | decision | human | S | V18 |
| 8 | Q10 | Call the feature freeze for v0.2.0 | decision | human | S | none open |
| 9 | V19 | Run the stabilization walk | mac | human | M | V15 to V18 |
| 10 | D8 | Record Phase 4 and Phase 6 completion | docs | sonnet / auto | S | V17, V18, D6 |
| 11 | D7 | Draft the v0.2.0 release notes | docs | sonnet / auto | S | V19 |
| 12 | B9 | Cut v0.2.0 | mac | human | L | V19, D7 |
| 13 | D9 | Correct ADR 0021's stale method name and a click-path comment | docs | sonnet / supervised | S | none open |
| 14 | Q2 | Decide whether D4 is still wanted | decision | human | S | none open |
| 15 | D4 | Document a safeguard against project.godot losing its comments | docs | sonnet / auto | S | Q2 |
| 16 | Q11 | Decide whether to tighten the segment pick radius | decision | human | S | none open |
| 17 | V5 | Exercise the dco job on a deliberately unsigned commit | mac | human | S | none open |

The 17 open items are 0 code, 5 docs and 12 yours (7 `mac`, 5 `decision`).
Focus is rows 1 to 9. The dispatch picks D9 for Cowork (supervised); no Claude
Code item is eligible, so the week is gated on Brent's walks.

### Yours this week

- **V16 first.** It unblocks D6 and V19. Then V15, V18 and V17 (each unblocks
  V19), then Q12 and Q13 once V17 and V18 show the behaviour, then Q10, then V19.
- **D9 (supervised).** ADR 0021 is on the forbidden list: `tools/warden cowork D9`,
  read the diff; the ADR status change is yours.
- **Q2, Q11, V5.** Small and independent; Q2 gates D4.

## 4. Drift and risks

- **Nothing since C19 has been walked windowed.** Seventeen features merged on
  tests and CI alone, and a week has passed with no log of a walk. This is the
  main risk to the freeze approach.
- **C39 is invisible in v0.2.0.** Bow Valley has no river tiles; the overlay is
  verified by tests only (Assumed, from the 2026-10-30 log). Open call: Q12.
- **Two untested seams in `Main`** (C34 key routing, C40's `_autosave` versus
  `_quick_save`). V18 and V17 are the check (Assumed).
- **Desktop-build artifacts expire from 2026-11-13** (github-state `artifacts`),
  four days from now. v0.1.0 Release assets are unaffected.

## Verification

- **Confirmed** (facts.json at `f33dfa9`; github-state at
  2026-11-09T17:22:58+00:00): `latest_main_run` success on `f33dfa9`; 0 open
  pull requests; #115 and #116 merged; build case next, tag `v0.1.0`; no ruleset
  drift; `week.json` item statuses (49 done, 18 open before D10, 17 after).
- **Assumed** (carried from [[../daily-logs/2026-10-30]]): Bow Valley has no
  river tiles; the C34 and C40 seams are untested; no windowed walk since C19.
- **Unverifiable** this run: whether any walk happened but was not logged; the
  local suite (the Cowork VM has no Godot); whether the gitop hook is set.

## Related

- [[2026-11-02-next-build]]
- [`docs/plan/week.json`](../../docs/plan/week.json)
- [`docs/plan/routing.md`](../../docs/plan/routing.md)
- [roadmap](../../docs/roadmap.md) Phase 4 and Phase 6
