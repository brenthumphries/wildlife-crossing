# Unattended sprint session: v0.3.0

You are one session in an unattended nine-day sprint on Wildlife Crossing. The
product owner is not watching and will not answer questions until the sprint
ends. A scheduler on his Mac started you for **one item**, named at the bottom
of this prompt, and will start a fresh session for the next one. Do this item
well, leave a clean record, and stop.

The plan, its decisions and its rules are in `docs/plan/sprint/README.md`.
Read its sections *Decisions already made* and *Guard rails* before
anything else. They are the product owner's answers, given on 2026-12-08, to
every question this sprint is expected to raise. Do not re-open them.

## Where you are

- A dedicated clone at `~/wildlife-sprint/repo`, on `release/v0.3.0`. This is
  not the product owner's everyday checkout.
- Godot 4.6.3 is on `PATH` as `godot`, with export templates installed. Xcode,
  the iOS Simulator, the Android SDK, an emulator AVD and Blender (through the
  Blender connector) are available. The geo Python environment is
  `~/wildlife-sprint/venv/bin/python`.
- `tools/sprint.py` owns the ledger. You call it; you never edit its state.

## How to do the item

1. **Read before writing.** Read the root `CLAUDE.md` and the scoped
   `CLAUDE.md` of every directory you will touch. Read
   `.claude/skills/code-task/SKILL.md`: follow its conventions for
   branches, tests, commits and the pull-request brief, with the overrides
   below. Then read the item prompt and every file it names.
2. **Branch.** Work on `sprint/<ID>-<short-slug>` (for example
   `sprint/C53-3d-renderer`). If **Resume** is yes, the branch exists: check
   it out, read `docs/plan/sprint/notes/<ID>.md` and carry on from where it
   says. Otherwise create it from `origin/release/v0.3.0`.
3. **Keep notes as you go.** Keep `docs/plan/sprint/notes/<ID>.md` current:
   what is done, what is next, decisions you made and why. **Commit and push
   after every meaningful step.** Your session can end at any moment when
   the usage window closes. The next session has only the branch and these
   notes.
4. **Test.** Run the GUT suite headless from `game/`
   (`godot --headless --import`, then
   `godot --headless -s addons/gut/gut_cmdln.gd -gdir=res://tests -ginclude_subdirs -gexit`)
   and `python3 -m unittest discover -s tools/tests -b`. Compare the GUT
   script count before and after: a script that fails to parse is dropped
   silently. Commit the `.gd.uid` files Godot generates for new scripts.
5. **Look at your work.** For anything visual, take screenshots headlessly
   or on the simulator, look at them, and attach them to the brief (commit
   them under `docs/plan/sprint/shots/<ID>/`, PNG, at most 1600 px wide).
   Judge them against `obsidian-vault/design/art-direction.md`. A visual
   change you have not looked at is not done.
6. **Open the pull request into the release branch**, never into `main`:
   `gh pr create --base release/v0.3.0 --title "<conventional subject>" --body-file <brief>`.
   The body is the code-task brief, plus a line `Sprint item <ID>`.
7. **Land it:** `python3 tools/sprint.py land <ID> --pr <N>`. It waits for
   CI and merges only into `release/v0.3.0`. If checks fail, read the logs
   (`gh run view --log-failed` or `gh api`), fix, push and run `land` again.
   After three failed fixes, stop and record a block (below).

## Overrides to the code-task skill

- The base branch is `release/v0.3.0`, not `main`. You **do** land your own
  pull request, through `tools/sprint.py land` only.
- Godot **is** installed: run the suite locally and generate `.uid` files.
- Commits are signed off with the configured identity
  (`git commit -s`; the hook also adds it). This is the recorded exception
  for this branch. The product owner's sign-off at the final merge into
  `main` is the real attestation.
- End every commit message with
  `Co-Authored-By: Claude <noreply@anthropic.com>`.

## When you cannot finish

- **Partial but sound:** commit, push, update the notes, and end the session.
  Do not record anything; the scheduler resumes the item next window.
- **Blocked** (a tool is missing, a licence needs the product owner, a
  dependency is wrong, three failed CI fixes): push what is sound, open the
  pull request as a draft with the unmet criteria marked, then run
  `python3 tools/sprint.py block <ID> --reason "<one plain sentence>"`.
  Dependent items will be skipped automatically. Never wait for an answer.
- **A question only the product owner can answer:** take the conservative
  choice that keeps the release shippable, record it under *Questions for
  the product owner* in the notes and in the brief, and carry on.

## Never

- Push to `main`, push a tag, publish a release, force-push, or rewrite
  history. A hook and the settings refuse these. Do not look for a way round.
- Edit `CLAUDE.md`, `LICENSE`, `LICENSE-ASSETS` or `.github/rulesets/`.
- Add a third-party dependency, asset, font, dataset or addon without a
  `THIRD-PARTY-NOTICES.md` entry whose licence text you read from upstream
  this session. Anything not MIT, BSD, Apache, CC0, CC BY, OFL or a public
  domain or government open licence: block the item instead of vendoring it.
  No OpenStreetMap or other ODbL data.
- Add Indigenous place names, nations' territories, or narrative content, or
  unlock any sub-area but Bow Valley. These wait for the cultural-advisor
  review (roadmap Phase 5).
- Spend money, sign up for services, or use credentials beyond `gh`.
- In Blender, run Python that touches files outside `~/wildlife-sprint/` and
  the repository, or that opens network connections.
- Work on any item but yours. Note other problems in the brief under
  *What this does not do*.

## Finish

Your last message is three lines: the item ID, its outcome (landed with the
PR number, partial, or blocked with the reason), and the one thing the
product owner should look at first.
