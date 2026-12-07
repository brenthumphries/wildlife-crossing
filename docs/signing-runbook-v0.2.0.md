---
title: "Signing Runbook v0.2.0: Cutting a Release"
date: 2026-12-07
tags: [release, signing, process]
status: active
---

## What this is

The steps to cut a Wildlife Crossing release: build the three desktop exports,
sign and notarize the macOS `.dmg`, checksum and GPG-sign everything, publish a
GitHub Release, and test it as a stranger would. It was rewritten for v0.2.0
from the original, [signing-runbook.md](signing-runbook.md), which is kept
unchanged for reference. It replaces that file as the one to follow.

The reasoning behind signing (what is signed, what is not, and why Windows is
left unsigned) is in [ADR 0018](adr/0018-code-signing-and-notarization.md).
This file is only the procedure.

## How to use it

- **Do the steps in order, in one Terminal tab.** Each step has the same
  parts: what it does, a **Claude prompt** you can paste into Claude Code (in
  the `~/projects/wildlife-crossing` folder), and the **Terminal** commands if
  you would rather run it yourself.
- **Every command is a single line in its own box.** Paste one box at a time.
  Pasting several lines at once can run them together.
- **Each step ends with "You should see".** If you do not see it, stop and go
  to [If something goes wrong](#if-something-goes-wrong).
- **Only you can do the steps marked "You".** They need your passphrase, your
  clicks, your Apple or GitHub account, or a second Mac. Claude can do the rest,
  and will stop and ask where it needs you.
- **Claude never reads your Apple key or your passphrase.** The prompts say so.
  Do not paste either into the chat.

## The cut at a glance

| # | Step | Who | Time |
|---|---|---|---|
| 0 | Set up this Terminal tab | You | 2 min |
| 1 | Pre-flight checks | Claude | 5 min |
| 2 | Commit the version bump, finalise the release notes | You, then Claude | 15 min, plus merges |
| 3 | Build the three exports | Claude | 10 min, mostly waiting on Apple |
| 4 | Check the Windows and Linux packs | Claude | 2 min |
| 5 | Rebuild the `.dmg` with the notices, sign, notarize, staple | Claude | 15 min |
| 6 | Checksum the files and sign the manifest | Claude, you type the passphrase | 5 min |
| 7 | Tag, create the Release, publish it | You say go, Claude runs | 10 min |
| 8 | Test it as a stranger (the clean-Mac test A8, and Windows and Linux) | You | 20 min |
| 9 | Close out | Claude | 10 min |

## Decide before you start

**Pre-release or full release?** v0.1.0 was published as a **pre-release**.
GitHub's "latest release" link skips pre-releases, so a pre-release stays off
the default download link until you promote it. The steps below publish v0.2.0
as a pre-release, then promote it after the clean-Mac test passes (Step 8). To
publish it as a full release straight away, delete the word `--prerelease` in
Step 7.

## What changed from the old runbook

Things you used to do that are now done once and for all (see
[One-time setup](#one-time-setup-already-done)):

- Apple enrolment, the Developer ID certificate, the Xcode licence and the
  App Store Connect API key (old A1 to A4).
- The macOS export preset: codesign, notarization, Team ID and identity are
  already set in `game/export_presets.cfg` (old A5).
- The GPG signing key and its public key (old B1 and B2).

Things the old runbook got wrong or left out:

- **No release steps.** It stopped at the checksum. It had nothing on tagging,
  the GitHub Release, or the Windows and Linux launch checks. These are Steps 7
  and 8 now.
- **A leftover work folder could poison the next cut.** The old DMG steps used
  a fixed `~/wc-dmg-work` folder, and the one from v0.1.0 is still on this Mac
  with the old app in it. Everything is now per-version (`~/wc-dmg-work-v0.2.0`).
- **Placeholders you had to edit** (`<your name> (<Team ID>)`, `vX.Y.Z`) are
  now variables set once in Step 0.
- **The "suggested order" table was for v0.1.0** and is gone.
- **Part C's release-notes reference** pointed at the v0.1.0 notes. The Windows
  warning now lives in the v0.2.0 notes (Known issues).

## Step 0. Set up this Terminal tab (You)

Open a new Terminal tab. Use this one tab for the whole cut. If you open another,
repeat this step in it.

```bash
cd ~/projects/wildlife-crossing
```

```bash
export VERSION=0.2.0
```

```bash
export STAGE=~/wc-release-v$VERSION
```

```bash
export WORK=~/wc-dmg-work-v$VERSION
```

```bash
export SIGN_ID="$(security find-identity -v -p codesigning | grep 'Developer ID Application' | head -1 | sed 's/.*"\(.*\)"/\1/')"
```

```bash
echo "$SIGN_ID"
```

**You should see:** `Developer ID Application: Brent Humphries (TSJJSCHY4Z)`. If
the line is empty, the certificate is missing or expired; see the one-time setup.

Now the Apple notarization credentials. They live in one file outside the repo.
Check it:

```bash
test -f ~/.wc-release-env && echo found || echo missing
```

If it says `found`, load it (this prints nothing):

```bash
source ~/.wc-release-env
```

If it says `missing`, create it once. This makes the file and opens it for you
to fill in:

```bash
printf 'export GODOT_MACOS_NOTARIZATION_API_UUID="PASTE-ISSUER-ID"\nexport GODOT_MACOS_NOTARIZATION_API_KEY_ID="PASTE-KEY-ID"\nexport GODOT_MACOS_NOTARIZATION_API_KEY="/full/path/to/AuthKey_XXXX.p8"\n' > ~/.wc-release-env
```

```bash
chmod 600 ~/.wc-release-env
```

```bash
open -e ~/.wc-release-env
```

Replace the three placeholders with your **Issuer ID** and **Key ID** from
<https://appstoreconnect.apple.com/access/integrations/api>, and the full path to
your `AuthKey_XXXX.p8` file. Save, then run `source ~/.wc-release-env`. If you no
longer have the `.p8` file, create a new key on that page (Apple only lets you
download a key once). Never put these values in the repo.

## Step 1. Pre-flight checks (Claude)

Confirms the Mac, the repo and the accounts are ready, before you spend an hour
on a build that cannot finish.

**Claude prompt:**

```text
Run the pre-flight for the v0.2.0 release from docs/signing-runbook-v0.2.0.md, Step 1.
Work in ~/projects/wildlife-crossing. Use VERSION=0.2.0. Report each check as pass or
fail with the command output. Do not read, print or cat ~/.wc-release-env or any .p8
file. Stop and tell me about any fail.

1. On branch main, up to date with origin/main (git fetch, then compare). git status
   --short must show nothing except game/export_presets.cfg and game/project.godot if I
   have not committed the version bump yet.
2. game/project.godot config/version and the four version fields in
   game/export_presets.cfg (file_version, product_version, short_version, version) all
   read 0.2.0.
3. The macOS preset in game/export_presets.cfg has codesign/codesign=3,
   notarization/notarization=2, a Developer ID identity and Team ID, and
   codesign/entitlements/debugging=false. The Windows preset has codesign/enable=false.
4. git check-ignore -v AuthKey_ABCD1234.p8 cert.p12 dev.cer key.pem private.key
   profile.mobileprovision .env prints seven lines.
5. gh api repos/brenthumphries/wildlife-crossing --jq .security_and_analysis shows secret
   scanning and push protection enabled.
6. security find-identity -v -p codesigning lists a Developer ID Application identity.
7. gpg --list-secret-keys lists fingerprint 7F68A7E06349DA136226F04E2D5F1ED6EFFC08FD, not
   expired.
8. godot --version prints 4.6.3, and ~/Library/Application Support/Godot/export_templates
   has 4.6.3.stable.
9. ~/.wc-release-env exists (test -f only), and at least 5 GB of disk is free.
10. The latest CI run on main is a success (gh run list --branch main --limit 1).
11. ~/wc-dmg-work-v0.2.0 and ~/wc-release-v0.2.0 do not exist yet.
```

**Terminal, if you prefer:**

```bash
git fetch -q && git status -sb | head -1 && git status --short
```

```bash
grep -n 'version' game/export_presets.cfg | grep -E 'file_version|product_version|short_version|application/version'
```

```bash
grep -n 'config/version' game/project.godot
```

```bash
git check-ignore -v AuthKey_ABCD1234.p8 cert.p12 dev.cer key.pem private.key profile.mobileprovision .env | wc -l
```

```bash
gh api repos/brenthumphries/wildlife-crossing --jq .security_and_analysis
```

```bash
gpg --list-secret-keys --keyid-format long
```

```bash
godot --version
```

```bash
gh run list --branch main --limit 1
```

**You should see:** `main` level with `origin/main`; every version field reading
`0.2.0`; `7` from the ignore check; secret scanning and push protection
`enabled`; the GPG key `7F68 A7E0 …` listed and not expired; `4.6.3.stable…`;
and the latest CI run `completed success`.

## Step 2. Commit the version bump, then finalise the release notes

The version fields must be `0.2.0` on `main` before you build, so the binaries
report the version the tag names. `game/export_presets.cfg` is a file Claude does
not edit or commit; you do. The release notes are Claude's.

### 2a. Commit the version bump (You)

Your edits to `game/export_presets.cfg` and `game/project.godot` may already be
in your working copy. Look at exactly what changed:

```bash
git diff game/export_presets.cfg game/project.godot
```

**You should see:** only the five version lines changing from `0.1.0` to `0.2.0`
(`file_version`, `product_version`, `short_version`, `version`, and
`config/version`). **Nothing else, and no key, ID or password.** If anything else
changed, stop.

```bash
git checkout -b chore/version-$VERSION
```

```bash
git add game/export_presets.cfg game/project.godot
```

```bash
git commit -m "chore: set version to $VERSION"
```

```bash
git push -u origin HEAD
```

```bash
gh pr create --fill --base main
```

Wait for CI to go green and merge it on GitHub. Then:

```bash
git checkout main && git pull --ff-only
```

### 2b. Finalise the release notes (Claude)

**Claude prompt:**

```text
Finalise docs/release-notes/v0.2.0.md for the v0.2.0 release, using
docs/signing-runbook-v0.2.0.md Step 2b. Work on a new branch docs/release-notes-v0.2.0-final
off main.

1. Set date to today and status to active. Remove the "Draft." blockquote at the top.
2. Write the "Downloads and verification" section from the one in docs/release-notes/v0.1.0.md.
   Same file table: wildlife-crossing.dmg (macOS, signed and notarized), wildlife-crossing.exe
   with wildlife-crossing.pck (Windows, unsigned), wildlife-crossing.x86_64 with the same .pck
   (Linux, unsigned), LICENSE and THIRD-PARTY-NOTICES.md, SHA256SUMS.txt and
   SHA256SUMS.txt.asc. Keep the GPG fingerprint block and the two verify commands. Check the
   fingerprint against wildlife-crossing-signing-key.asc and README.md.
3. In Known issues, keep the Windows warning (unsigned build, what SmartScreen shows, More
   info then Run anyway). Remove anything that is no longer true. Do not add claims you
   cannot check.
4. Check every PR and Linear ID in the file is merged or exists. No em-dashes.
5. Commit with a Conventional Commits message, push, open a PR, and tell me the number.
   Do not merge it.
```

Merge that PR on GitHub when CI is green, then:

```bash
git checkout main && git pull --ff-only
```

**You should see:** `git status --short` prints nothing, and `git log -1` is the
merge of the release-notes PR.

## Step 3. Build the three exports (Claude)

Builds Windows, Linux and macOS from the clean `main` checkout. The macOS export
signs the app and sends it to Apple, which takes a few minutes. Claude records
the commit it built from, so Step 7 can tag exactly that commit.

**Claude prompt:**

```text
Build the v0.2.0 exports from docs/signing-runbook-v0.2.0.md, Step 3. Work in
~/projects/wildlife-crossing on main. Stop at the first error and show me the output.
Do not read, print or cat ~/.wc-release-env or any .p8 file. Put "source ~/.wc-release-env &&"
in front of the macOS export command only.

1. git status --short must be empty. Run git rev-parse HEAD and save the full hash to
   ~/wc-built-from-v0.2.0.txt.
2. rm -rf builds, then mkdir -p builds/wildlife-crossing-macos
   builds/wildlife-crossing-windows-x86_64 builds/wildlife-crossing-linux-x86_64.
3. cd game, run godot --headless --import, then export, in this order:
   godot --headless --export-release "Windows x86_64" ../builds/wildlife-crossing-windows-x86_64/wildlife-crossing.exe
   godot --headless --export-release "Linux x86_64" ../builds/wildlife-crossing-linux-x86_64/wildlife-crossing.x86_64
   godot --headless --export-release "macOS" ../builds/wildlife-crossing-macos/wildlife-crossing.dmg
   A macOS keychain dialog may appear asking to use my signing key; tell me if it seems stuck.
4. After the exports, git status --short must still be empty (Godot must not have changed
   game/export_presets.cfg). If it shows a change, show me git diff and stop.
5. Report the sizes of the five files and the saved commit hash.
```

**Terminal, if you prefer:**

```bash
git status --short
```

```bash
git rev-parse HEAD > ~/wc-built-from-v$VERSION.txt && cat ~/wc-built-from-v$VERSION.txt
```

```bash
rm -rf builds && mkdir -p builds/wildlife-crossing-macos builds/wildlife-crossing-windows-x86_64 builds/wildlife-crossing-linux-x86_64
```

```bash
cd game && godot --headless --import
```

```bash
godot --headless --export-release "Windows x86_64" ../builds/wildlife-crossing-windows-x86_64/wildlife-crossing.exe
```

```bash
godot --headless --export-release "Linux x86_64" ../builds/wildlife-crossing-linux-x86_64/wildlife-crossing.x86_64
```

```bash
source ~/.wc-release-env && godot --headless --export-release "macOS" ../builds/wildlife-crossing-macos/wildlife-crossing.dmg
```

```bash
cd .. && git status --short
```

**You should see:** each export finishing without an error, and the last
`git status --short` printing nothing. If a keychain window asks whether
`codesign` may use your key, choose **Always Allow**.

## Step 4. Check the Windows and Linux packs (Claude)

The two packs should be identical, so only one is published (GitHub Release
files cannot share a name). The gate also checks that the packs hold the game
data and no test code.

**Claude prompt:**

```text
Run Step 4 of docs/signing-runbook-v0.2.0.md in ~/projects/wildlife-crossing. cmp the
Windows and Linux wildlife-crossing.pck files under builds/. Then run
python3 tools/check_pck_contents.py on each pack with --data-dir game/data. Report the
results. If the packs differ, stop and tell me; they would need different file names.
```

**Terminal, if you prefer:**

```bash
cmp builds/wildlife-crossing-windows-x86_64/wildlife-crossing.pck builds/wildlife-crossing-linux-x86_64/wildlife-crossing.pck && echo identical
```

```bash
python3 tools/check_pck_contents.py builds/wildlife-crossing-linux-x86_64/wildlife-crossing.pck --data-dir game/data
```

```bash
python3 tools/check_pck_contents.py builds/wildlife-crossing-windows-x86_64/wildlife-crossing.pck --data-dir game/data
```

**You should see:** `identical`, then `OK` twice.

## Step 5. Rebuild the `.dmg` with the notices, sign, notarize, staple (Claude)

Godot's `.dmg` holds only the app. The licence files must sit next to it, and
changing the image means signing and notarizing it again. This is the longest
step. The first image Godot made is kept only as a backup; it is not shipped.

**Claude prompt:**

```text
Do Step 5 of docs/signing-runbook-v0.2.0.md in ~/projects/wildlife-crossing: rebuild the
macOS .dmg with LICENSE and THIRD-PARTY-NOTICES.md inside, then sign, notarize, staple and
verify it. VERSION=0.2.0, WORK=~/wc-dmg-work-v0.2.0. Get the signing identity with:
security find-identity -v -p codesigning | grep "Developer ID Application" | head -1
Do not read, print or cat ~/.wc-release-env or any .p8 file; put "source ~/.wc-release-env &&"
in front of the notarytool command only. Stop at the first failure and show me the output.

1. mkdir -p $WORK/stage and move builds/wildlife-crossing-macos/wildlife-crossing.dmg to
   $WORK/godot-original.dmg (so builds/ holds only what ships).
2. hdiutil attach -readonly -nobrowse -mountpoint $WORK/mnt $WORK/godot-original.dmg. Copy
   the app with ditto (not cp): ditto $WORK/mnt/"Wildlife Crossing.app" $WORK/stage/"Wildlife
   Crossing.app". Then hdiutil detach $WORK/mnt.
3. cp LICENSE THIRD-PARTY-NOTICES.md into $WORK/stage.
4. codesign --verify --deep --strict --verbose=2 on the staged app. It must say valid on disk.
5. hdiutil create -volname "Wildlife Crossing" -srcfolder $WORK/stage -format UDZO -ov
   builds/wildlife-crossing-macos/wildlife-crossing.dmg
6. codesign --sign "<the Developer ID identity string>" --timestamp on that .dmg.
7. xcrun notarytool submit builds/wildlife-crossing-macos/wildlife-crossing.dmg --key
   "$GODOT_MACOS_NOTARIZATION_API_KEY" --key-id "$GODOT_MACOS_NOTARIZATION_API_KEY_ID" --issuer
   "$GODOT_MACOS_NOTARIZATION_API_UUID" --wait. The status must be Accepted. If Invalid, run
   xcrun notarytool log <submission-id> with the same three options and show me the reason.
8. xcrun stapler staple, then xcrun stapler validate, then spctl -a -vvv -t install on the .dmg.
   spctl must say accepted with source=Notarized Developer ID.
9. python3 tools/check_pck_contents.py builds/wildlife-crossing-macos/wildlife-crossing.dmg
   --data-dir game/data.
10. Mount the .dmg read-only and confirm it lists LICENSE, THIRD-PARTY-NOTICES.md and
    Wildlife Crossing.app, that the two notices are identical to the repo's (cmp), and that
    /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" on the app's Info.plist
    prints 0.2.0. Detach it.
11. Report the notarization submission id and the final .dmg size.
```

**Terminal, if you prefer** (each box one at a time; the signing identity is the
`$SIGN_ID` from Step 0):

```bash
mkdir -p $WORK/stage && mv builds/wildlife-crossing-macos/wildlife-crossing.dmg $WORK/godot-original.dmg
```

```bash
hdiutil attach -readonly -nobrowse -mountpoint $WORK/mnt $WORK/godot-original.dmg
```

```bash
ditto $WORK/mnt/"Wildlife Crossing.app" $WORK/stage/"Wildlife Crossing.app" && hdiutil detach $WORK/mnt
```

```bash
cp LICENSE THIRD-PARTY-NOTICES.md $WORK/stage/
```

```bash
codesign --verify --deep --strict --verbose=2 $WORK/stage/"Wildlife Crossing.app"
```

```bash
hdiutil create -volname "Wildlife Crossing" -srcfolder $WORK/stage -format UDZO -ov builds/wildlife-crossing-macos/wildlife-crossing.dmg
```

```bash
codesign --sign "$SIGN_ID" --timestamp builds/wildlife-crossing-macos/wildlife-crossing.dmg
```

```bash
source ~/.wc-release-env && xcrun notarytool submit builds/wildlife-crossing-macos/wildlife-crossing.dmg --key "$GODOT_MACOS_NOTARIZATION_API_KEY" --key-id "$GODOT_MACOS_NOTARIZATION_API_KEY_ID" --issuer "$GODOT_MACOS_NOTARIZATION_API_UUID" --wait
```

```bash
xcrun stapler staple builds/wildlife-crossing-macos/wildlife-crossing.dmg
```

```bash
xcrun stapler validate builds/wildlife-crossing-macos/wildlife-crossing.dmg
```

```bash
spctl -a -vvv -t install builds/wildlife-crossing-macos/wildlife-crossing.dmg
```

```bash
python3 tools/check_pck_contents.py builds/wildlife-crossing-macos/wildlife-crossing.dmg --data-dir game/data
```

```bash
hdiutil attach -readonly -nobrowse -mountpoint $WORK/check builds/wildlife-crossing-macos/wildlife-crossing.dmg
```

```bash
ls $WORK/check && cmp LICENSE $WORK/check/LICENSE && cmp THIRD-PARTY-NOTICES.md $WORK/check/THIRD-PARTY-NOTICES.md && /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" $WORK/check/"Wildlife Crossing.app/Contents/Info.plist"
```

```bash
hdiutil detach $WORK/check
```

**You should see:**
- `valid on disk` from the staged-app check;
- `status: Accepted` from notarytool (if `Invalid`, run
  `xcrun notarytool log <submission-id>` with the same three options as the
  submit and read the reason);
- `The staple and validate action worked!` from the staple, then
  `The validate action worked!` from the validate;
- `accepted` and `source=Notarized Developer ID` from `spctl`;
- `OK` from the pack gate;
- `LICENSE`, `THIRD-PARTY-NOTICES.md` and `Wildlife Crossing.app` listed, no
  output from the two `cmp` commands, and `0.2.0` printed.

If `codesign` asks to use your key, choose **Always Allow**.

## Step 6. Checksum the files and sign the manifest (Claude, you type the passphrase)

The manifest lists every file you will publish, by flat name, so a user can
check their downloads in one folder. It is built **after** stapling, because
stapling changes the `.dmg`'s bytes. Read it before it is signed: you are
vouching for exactly these files.

**Claude prompt:**

```text
Do Step 6 of docs/signing-runbook-v0.2.0.md in ~/projects/wildlife-crossing. VERSION=0.2.0,
STAGE=~/wc-release-v0.2.0. Stop at the first failure.

1. mkdir $STAGE (it must not exist yet; if it does, stop and tell me).
2. Copy into $STAGE: builds/wildlife-crossing-macos/wildlife-crossing.dmg,
   builds/wildlife-crossing-windows-x86_64/wildlife-crossing.exe, builds/wildlife-crossing-windows-x86_64/wildlife-crossing.pck,
   builds/wildlife-crossing-linux-x86_64/wildlife-crossing.x86_64, LICENSE and THIRD-PARTY-NOTICES.md.
3. cd $STAGE, run shasum -a 256 on those six files by name, write the output to SHA256SUMS.txt,
   and show it to me. Paths must be flat (no ./ or folder names).
4. Run gpg --armor --detach-sign SHA256SUMS.txt. A passphrase window will appear for me. If
   the command fails because the window was dismissed, tell me and run it again.
5. Run gpg --verify SHA256SUMS.txt.asc SHA256SUMS.txt and shasum -a 256 -c SHA256SUMS.txt in
   $STAGE. Report both. The signing key fingerprint must be 7F68 A7E0 6349 DA13 6226 F04E 2D5F
   1ED6 EFFC 08FD.
6. Copy the commit hash from ~/wc-built-from-v0.2.0.txt into $STAGE/BUILT_FROM.txt.
```

**Terminal, if you prefer:**

```bash
mkdir $STAGE
```

```bash
cp builds/wildlife-crossing-macos/wildlife-crossing.dmg builds/wildlife-crossing-windows-x86_64/wildlife-crossing.exe builds/wildlife-crossing-windows-x86_64/wildlife-crossing.pck builds/wildlife-crossing-linux-x86_64/wildlife-crossing.x86_64 LICENSE THIRD-PARTY-NOTICES.md $STAGE/
```

```bash
cd $STAGE && shasum -a 256 wildlife-crossing.dmg wildlife-crossing.exe wildlife-crossing.pck wildlife-crossing.x86_64 LICENSE THIRD-PARTY-NOTICES.md > SHA256SUMS.txt && cat SHA256SUMS.txt
```

```bash
gpg --armor --detach-sign SHA256SUMS.txt
```

```bash
gpg --verify SHA256SUMS.txt.asc SHA256SUMS.txt
```

```bash
shasum -a 256 -c SHA256SUMS.txt
```

```bash
cp ~/wc-built-from-v$VERSION.txt $STAGE/BUILT_FROM.txt && cd ~/projects/wildlife-crossing
```

**You should see:** six lines in the manifest with no folder names;
`Good signature from "Brent Humphries <brent.humphries@gmail.com>"` with the
fingerprint `7F68 A7E0 6349 DA13 6226 F04E 2D5F 1ED6 EFFC 08FD`; and `OK` on
all six files. **You:** when the passphrase window appears, type your GPG
passphrase there. Do not type it into Claude. If you dismiss the window, the
command fails with an error; run it again.

## Step 7. Tag, create the Release, publish it

This is the first public step. Nothing before it is visible to anyone else.
Claude creates the tag and a **draft** Release, checks it, and waits for you to
say publish.

**You** say go. Then:

**Claude prompt:**

```text
Do Step 7 of docs/signing-runbook-v0.2.0.md in ~/projects/wildlife-crossing for v0.2.0. I say go
for the tag and the draft Release. Do NOT publish the draft until I say "publish".

1. Check git rev-parse HEAD equals the hash in ~/wc-built-from-v0.2.0.txt, and git status --short
   is empty. If either fails, stop. The tag must point at the commit the binaries were built from.
2. Create an annotated tag: git tag -a v0.2.0 -m "Wildlife Crossing v0.2.0" and push it:
   git push origin v0.2.0.
3. Make the release body: strip the front matter from docs/release-notes/v0.2.0.md into
   ~/wc-release-notes-body-v0.2.0.md (awk 'BEGIN{n=0} /^---$/{n++; next} n>=2' file). Read it
   to me in two lines: the date and the first heading.
4. Create the draft: gh release create v0.2.0 --draft --prerelease --title "Wildlife Crossing
   v0.2.0" --notes-file ~/wc-release-notes-body-v0.2.0.md, then the eight files in
   ~/wc-release-v0.2.0 (wildlife-crossing.dmg, .exe, .pck, .x86_64, LICENSE,
   THIRD-PARTY-NOTICES.md, SHA256SUMS.txt, SHA256SUMS.txt.asc). Do not upload BUILT_FROM.txt.
5. Check the draft: gh release view v0.2.0 --json isDraft,isPrerelease,assets. Report the eight
   asset names and sizes, and compare each size to the local file.
6. Download the draft's assets into a new empty folder ~/wc-verify-v0.2.0 with gh release download
   v0.2.0 --dir, and run gpg --verify and shasum -a 256 -c there. Report the results.
7. Stop and wait for me to say "publish".
```

When Claude reports the draft is good, say "publish". Then Claude runs:

```bash
gh release edit v$VERSION --draft=false
```

**Terminal, if you prefer:**

```bash
test "$(git rev-parse HEAD)" = "$(cat ~/wc-built-from-v$VERSION.txt)" && echo same-commit
```

```bash
git tag -a v$VERSION -m "Wildlife Crossing v$VERSION" && git push origin v$VERSION
```

```bash
awk 'BEGIN{n=0} /^---$/{n++; next} n>=2' docs/release-notes/v$VERSION.md > ~/wc-release-notes-body-v$VERSION.md
```

```bash
gh release create v$VERSION --draft --prerelease --title "Wildlife Crossing v$VERSION" --notes-file ~/wc-release-notes-body-v$VERSION.md $STAGE/wildlife-crossing.dmg $STAGE/wildlife-crossing.exe $STAGE/wildlife-crossing.pck $STAGE/wildlife-crossing.x86_64 $STAGE/LICENSE $STAGE/THIRD-PARTY-NOTICES.md $STAGE/SHA256SUMS.txt $STAGE/SHA256SUMS.txt.asc
```

```bash
gh release view v$VERSION --json isDraft,isPrerelease,assets --jq '.isDraft, .isPrerelease, (.assets[] | "\(.size) \(.name)")'
```

```bash
mkdir ~/wc-verify-v$VERSION && gh release download v$VERSION --dir ~/wc-verify-v$VERSION
```

```bash
cd ~/wc-verify-v$VERSION && gpg --verify SHA256SUMS.txt.asc SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt; cd ~/projects/wildlife-crossing
```

When the draft looks right:

```bash
gh release edit v$VERSION --draft=false
```

**You should see:** `same-commit`; `true`, `true` and eight assets (the sizes
match your local files); a good signature and `OK` on all six files in the
download; and after the last command, the Release live at
`https://github.com/brenthumphries/wildlife-crossing/releases/tag/v0.2.0`.

## Step 8. Test it as a stranger (You)

The release is not done until it works for someone who has never had the project.

### 8a. The clean-Mac test (A8)

Use a Mac that has never had this project on it. If you only have one Mac, use a
new macOS user account (System Settings, Users & Groups) and say so in the log.

1. **Download the `.dmg` in a browser** (Safari or Chrome) from the Release page.
   Do not use `gh` or `curl`: they skip the "downloaded from the internet" mark,
   so Gatekeeper would not check anything.
2. Open the `.dmg`, drag the game to Applications, and open it.

**You should see: no Gatekeeper warning of any kind.** Not "unidentified
developer", not a right-click workaround, not a quarantine prompt. The title
screen opens and Play works. The disk image holds `LICENSE` and
`THIRD-PARTY-NOTICES.md` next to the app. If you see any warning, it is not done:
go to [If something goes wrong](#if-something-goes-wrong).

### 8b. Windows and Linux launch check

A GitHub workflow downloads the published Windows and Linux files, launches them
in a real window, and takes a screenshot of the title screen. Run it:

```bash
gh workflow run binary-check.yml -f tag=v$VERSION
```

```bash
sleep 20 && gh run list --workflow=binary-check.yml --limit 1
```

```bash
gh run view "$(gh run list --workflow=binary-check.yml --limit 1 --json databaseId --jq '.[0].databaseId')" --web
```

**You should see:** the run finishing `success` and, on its summary page, a title
screen screenshot for each of Windows and Linux. You judge the images: a title
screen, not a blank colour. (The workflow's default tag is `v0.1.0`, so always
pass `-f tag=`.)

### 8c. Promote it

If 8a and 8b pass, and you want v0.2.0 to be the default download:

```bash
gh release edit v$VERSION --prerelease=false
```

## Step 9. Close out (Claude)

**Claude prompt:**

```text
Close out the v0.2.0 release (docs/signing-runbook-v0.2.0.md, Step 9). Run /bops:log for today:
record that v0.2.0 was cut, the commit it was built from (~/wc-built-from-v0.2.0.txt), the
notarization submission id, the Release URL, the results of the clean-Mac test and the
binary-check run (I will tell you the results), whether it was promoted from pre-release, and
anything that went wrong or was fixed in the runbook. Then list the Linear issues this closes
(B9 and anything tied to it) and tell me; do not change Linear yourself. List any runbook
corrections as a short list so I can decide what to change.
```

When the clean-Mac test has passed, you can delete the working folders. They
hold only copies, and the Release has the files:

```bash
rm -rf ~/wc-dmg-work-v$VERSION ~/wc-verify-v$VERSION
```

Keep `~/wc-release-v$VERSION` until you have recorded the result. The older
`~/wc-dmg-work`, `~/wc-release-v0.1.0` and `~/wc-release-notes-body.md` are from
v0.1.0 and can go too.

## If something goes wrong

| What you see | What it means | What to do |
|---|---|---|
| `SIGN_ID` is empty in Step 0 | No valid Developer ID certificate | Create one: Xcode, Settings, Accounts, Manage Certificates, + Developer ID Application. An "Apple Development" certificate signs but fails notarization. |
| Godot export says the export template is missing | Templates not installed for this Godot version | Install them (see [export-setup.md](export-setup.md)); the folder must be named `4.6.3.stable`. |
| macOS export fails, or a keychain window keeps appearing | The signing key is locked or not allowed | Click **Always Allow** when asked, or unlock the login keychain, then re-run the macOS export. |
| `git status` shows a change to `export_presets.cfg` after an export | Godot rewrote the file | Run `git diff game/export_presets.cfg`. If it contains a key, ID or password, discard it with `git checkout game/export_presets.cfg` and never commit it. |
| `notarytool` says `Invalid` | Apple rejected the build | Run `xcrun notarytool log <submission-id>` with the same three options; the log names the file. Common causes: the debugging entitlement, an unsigned file inside the app, or a signing step missing `--timestamp`. |
| `notarytool` says authentication failed | The key, Key ID or Issuer ID is wrong | Open `~/.wc-release-env`, check the three values against App Store Connect, or create a new key. |
| `stapler validate` fails | Not stapled, or the file changed after stapling | Staple again. Do not touch the file afterwards. |
| `spctl` says `rejected` | Not notarized, or not stapled | Check the notarytool status and the staple. |
| Packs are not identical in Step 4 | The two builds differ | Stop. They need different file names in the Release; ask Claude. |
| `gpg` says no secret key, or the passphrase window never shows | Wrong keychain or pinentry problem | Run `gpg --list-secret-keys`. Try the signing command in your own Terminal tab. |
| `gpg` signing "cancelled" | You dismissed the passphrase window | Run the signing command again. |
| `shasum -c` says a file is missing | The manifest has folder paths | Rebuild it from inside the flat folder, naming the files (Step 6). |
| Step 7 says the commit hashes differ | `main` moved after the build | Do not tag. Rebuild from Step 3 on the current `main`, or check out the saved commit. |
| Clean-Mac test shows a Gatekeeper warning | The `.dmg` is not notarized and stapled, or was changed after stapling | Go back to Step 5 and run the three checks (`stapler validate`, `spctl`, the app's `codesign --verify`) on the published file. |

## One-time setup (already done)

These were done for v0.1.0 and do not repeat per release. They are here so you can
check them, and redo one if it lapses. As of 2026-12-07 all of them hold on this
Mac.

| What | How to check | Lapses when |
|---|---|---|
| Apple Developer Program, $99/year | The Developer ID certificate shows in Step 0 | The yearly renewal is missed |
| Developer ID Application certificate | `security find-identity -v -p codesigning` lists it | It expires (about five years) |
| Xcode command-line tools and licence | `xcrun --find notarytool` prints a path | A major Xcode update asks you to accept again: `sudo xcodebuild -license accept` |
| App Store Connect API key (Developer role) | `~/.wc-release-env` exists | You lose the `.p8` file; Apple will not give it again, so create a new key at <https://appstoreconnect.apple.com/access/integrations/api> |
| macOS export preset | Step 1 check 3 passes: codesign `3`, notarization `2`, your identity and Team ID, debugging `false` | Someone changes it in the Godot export dialog |
| Windows preset | Step 1 check 3 passes: `codesign/enable=false` | Never; keep it off (ADR 0018) |
| GPG signing key | `gpg --list-secret-keys` shows `7F68A7E06349DA136226F04E2D5F1ED6EFFC08FD` | It expires on **2029-08-26**. Extend it or make a new one; publish the new public key (repo root `wildlife-crossing-signing-key.asc`, keys.openpgp.org, the README fingerprint) |
| Public key published | `wildlife-crossing-signing-key.asc` at the repo root; fingerprint in `README.md` | A new key is made |
| GitHub secret scanning and push protection | Step 1 check 5 | Someone turns them off |
| Credential ignore patterns | Step 1 check 4 prints seven lines | `.gitignore` is edited |

To make a new GPG key, or a new certificate, follow the old runbook's parts B1,
B2 and A2 in [signing-runbook.md](signing-runbook.md); they are unchanged.

## Gotchas

- **`export_presets.cfg` is tracked in git and Godot writes whatever you type in
  the export dialog into it.** Use the environment variables in
  `~/.wc-release-env`, and run `git status --short` after every export. Do not
  untrack the file: CI's export job needs it and *Export desktop builds* is a
  required check on `main`.
- **Do not modify anything inside a signed app or `.dmg`.** It silently
  invalidates the signature; the failure shows up on someone else's Mac.
- **Checksum after stapling.** Stapling rewrites the `.dmg`.
- **Test the download in a browser.** `gh` and `curl` do not mark the file, so
  Gatekeeper would skip its check.
- **Stale files get shipped.** `builds/` is cleared at the start of Step 3 and
  `$STAGE` must not exist at the start of Step 6, so nothing old can be swept
  into the manifest. Read `SHA256SUMS.txt` before signing it.
- **GPG proves who made a file and that it is unchanged. It does not stop
  macOS or Windows from showing their own warnings.** The release notes must not
  blur the two.
- **Windows stays unsigned, on purpose.** The Windows warning is in the release
  notes' Known issues. Reopen the decision only through a new ADR (see old
  runbook Part C3).
- **CI does not export or sign macOS and never holds a signing key.** No secret
  goes into GitHub.

## Related

- [signing-runbook.md](signing-runbook.md), the original runbook, kept for reference
- [ADR 0018, code signing and notarization](adr/0018-code-signing-and-notarization.md)
- [ADR 0017, licensing](adr/0017-licensing.md), the notice obligations the binaries carry
- [release-notes/v0.2.0.md](release-notes/v0.2.0.md)
- [export-setup.md](export-setup.md), export presets and the pack gate
- [push-runbook.md](push-runbook.md), committing and pushing
- [`.github/workflows/binary-check.yml`](../.github/workflows/binary-check.yml), the Windows and Linux launch check
