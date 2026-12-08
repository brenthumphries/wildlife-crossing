---
title: "Starting the v0.3.0 sprint"
date: 2026-12-08
tags: [plan, sprint, runbook]
status: active
---

# Starting the v0.3.0 sprint

About 90 minutes on the Mac, most of it installs. Do the steps in order.
Nothing runs until step 9.

## 1. Before anything

- [ ] **Cut v0.2.0** (B9) with `docs/signing-runbook.md`. v0.3.0 builds on it.
- [ ] In your Claude account settings, make sure **extra usage is off**, so a
      limit stops the run instead of billing you.
- [ ] Review and merge the pull request that adds this sprint kit into `main`.
- [ ] **Apply the CI trigger yourself** (the session that wrote this kit couldn't push
      workflow changes). Either run `git apply docs/plan/sprint/ci-trigger.patch` on
      the kit's branch and push, or edit `.github/workflows/ci.yml` on GitHub (this
      works from a phone): under `pull_request:` change `branches: [ main ]` to
      `branches: [ main, 'release/**' ]` and commit to the kit's branch. It adds `release/**` to `ci.yml`'s
      `pull_request` branches. Without it, item pull requests get no checks and
      `tools/sprint.py land` waits 45 minutes and then refuses to merge every one.

## 2. Install what the sessions need

- [ ] **Godot 4.6.3** (already installed): confirm `godot --version` prints
      4.6.3 from a terminal. If it doesn't, add it to `PATH` (for example
      `ln -s /Applications/Godot.app/Contents/MacOS/Godot /opt/homebrew/bin/godot`).
      Confirm its **export templates** are installed (Editor → Manage Export
      Templates), including iOS and Android.
- [ ] **Xcode** with an iOS Simulator runtime (Xcode → Settings → Components).
      Open Xcode once to accept the licence.
- [ ] **Android Studio**: SDK Platform-Tools, Emulator, a recent SDK platform,
      **JDK 17**, and one AVD (for example Pixel 7, API 34). Put `adb` and
      `emulator` on `PATH`. In Godot: Editor Settings → Export → Android, set
      the SDK and the debug keystore paths.
- [ ] `brew install coreutils gh` (for `gtimeout`), then `gh auth status` is
      signed in.
- [ ] **Blender 5.3 open** with the Blender connector running. `claude mcp list`
      must show it. If its server name isn't `blender`, edit `mcp__blender` in
      `docs/plan/sprint/claude-settings.json` to match, in the clone from step 4.

## 3. The geo environment

```
mkdir -p ~/wildlife-sprint/{logs,state,cache}
python3 -m venv ~/wildlife-sprint/venv
~/wildlife-sprint/venv/bin/pip install numpy rasterio pyproj shapely pillow
```

## 4. The sprint clone and the release branch

```
git clone git@github.com:brenthumphries/wildlife-crossing.git ~/wildlife-sprint/repo
cd ~/wildlife-sprint/repo
git config core.hooksPath .githooks
git config user.name  "<your name as in your other commits>"
git config user.email "<your email as in your other commits>"
git checkout -b release/v0.3.0 origin/main
git push -u origin release/v0.3.0
```

## 5. Day 1 and preflight

```
python3 tools/sprint.py init --start $(date +%F)
python3 tools/sprint.py preflight
```

Fix every `FAIL` and run preflight again until it's all `ok`. The run cuts
on day 9, so starting on the 9th means the freeze is on the 16th and the
cut is on the 17th.

## 6. Keep the Mac awake

- [ ] Plugged in, lid open (or in clamshell mode with a display).
- [ ] `sudo pmset -c sleep 0 disksleep 0` (note your current values first with
      `pmset -g`, to restore them later).
- [ ] Turn off automatic macOS updates for the week so nothing restarts the Mac.

## 7. Check Claude Code headless works

```
cd ~/wildlife-sprint/repo
claude -p "Reply with the word ready." --settings docs/plan/sprint/claude-settings.json --output-format json
```

You should see `ready` and no sign-in prompt.

## 8. Install the scheduler (not started yet)

```
sed "s#YOUR_HOME#$HOME#g" docs/plan/sprint/com.wildlifecrossing.sprint.plist \
  > ~/Library/LaunchAgents/com.wildlifecrossing.sprint.plist
```

Optional: to run everything on Sonnet, add this inside the plist's top `<dict>`:

```
<key>EnvironmentVariables</key>
<dict><key>SPRINT_MODEL_OVERRIDE</key><string>sonnet</string></dict>
```

## 9. Go

```
launchctl load ~/Library/LaunchAgents/com.wildlifecrossing.sprint.plist
```

The job runs at once, and D11 starts within a minute. From here nothing needs you.

## While it runs (optional)

- On your phone: `docs/plan/sprint/STATUS.md` on the `release/v0.3.0` branch on GitHub.
- On the Mac: `tail -f ~/wildlife-sprint/logs/window.log`, or
  `python3 tools/sprint.py status` in the clone.
- If Blender quits, art items block and the rest carry on. Reopening it lets
  later art items run.
- **Pause:** `touch ~/wildlife-sprint/STOP`. **Resume:** delete the file.

## Day 9

1. Open the pull request B10 created (`release: v0.3.0`). Walk what its brief
   lists (about 30 minutes), and accept or reverse each decision it lists.
2. Merge it. That merge is your sign-off for the sprint's commits.
3. Tag and publish with the signing runbook.
4. Clean up: `launchctl unload ~/Library/LaunchAgents/com.wildlifecrossing.sprint.plist`,
   restore `pmset`, turn macOS updates back on, and turn the weekly routine
   back on.
