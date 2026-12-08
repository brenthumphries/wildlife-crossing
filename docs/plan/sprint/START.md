---
title: "Starting the v0.3.0 sprint"
date: 2026-12-08
tags: [plan, sprint, runbook]
status: active
---

# Starting the v0.3.0 sprint

Every step runs on the Mac, in Terminal. About an hour, less if the tools
below are already installed. Do the steps in order. Nothing runs until step 9.

## 1. Before anything

- [ ] **Cut v0.2.0** (B9) with `docs/signing-runbook.md`. v0.3.0 builds on it.
- [ ] In your Claude account settings, make sure **extra usage is off**, so a
      limit stops the run instead of billing you.
- [ ] Review and merge the pull request that adds this sprint kit into `main`.
- [ ] **Apply the CI trigger yourself** (the session that wrote this kit couldn't push
      workflow changes). On the Mac, in your everyday checkout:
      `git fetch origin claude/friendly-euler-noucqd && git switch claude/friendly-euler-noucqd`,
      then `git apply docs/plan/sprint/ci-trigger.patch`, commit with `-s`, and push. It adds `release/**` to `ci.yml`'s
      `pull_request` branches. Without it, item pull requests get no checks and
      `tools/sprint.py land` waits 45 minutes and then refuses to merge every one.

## 2. Install what the sessions need

Checked on 2026-12-08: Godot 4.6.3 with its iOS and Android templates,
Xcode 26.6 with simulators, Homebrew, coreutils, `gh` and Blender are already
installed. Missing: Java 17, the Android SDK with an emulator, and a
Python new enough for the map tools.

**Java 17 and Python 3.12** (Temurin asks for your password):

```
brew install --cask temurin@17
brew install python@3.12
/usr/libexec/java_home -v 17     # prints a path ending in temurin-17.jdk/Contents/Home
```

**Android SDK, emulator and one phone image**, from the command line (no Android Studio needed):

```
brew install --cask android-commandlinetools
export ANDROID_HOME="$HOME/Library/Android/sdk"
export JAVA_HOME="$(/usr/libexec/java_home -v 17)"
mkdir -p "$ANDROID_HOME"
yes | sdkmanager --sdk_root="$ANDROID_HOME" --licenses
sdkmanager --sdk_root="$ANDROID_HOME" "cmdline-tools;latest" "platform-tools" "emulator" \
  "platforms;android-35" "build-tools;35.0.1" "system-images;android-35;google_apis;arm64-v8a"
"$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager" create avd -n wc_phone \
  -k "system-images;android-35;google_apis;arm64-v8a" -d pixel_7
```

Item C44 checks these versions against Godot 4.6's Android export page and
installs anything else it asks for with `sdkmanager`.

**Put them on your shell's PATH** (the scheduler sets the same itself):

```
cat >> ~/.zprofile <<'ZP'
export ANDROID_HOME="$HOME/Library/Android/sdk"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export JAVA_HOME="$(/usr/libexec/java_home -v 17 2>/dev/null)"
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
ZP
source ~/.zprofile
adb version && emulator -list-avds     # should list wc_phone
```

**Tell Godot where they are.** Open Godot, then Editor → Editor Settings →
Export → Android:

- *Java SDK Path*: the output of `/usr/libexec/java_home -v 17`.
- *Android SDK Path*: `/Users/<you>/Library/Android/sdk`.
- *Debug Keystore*: if empty, create one and point at it:

  ```
  mkdir -p ~/wildlife-sprint/keys
  keytool -genkeypair -v -keystore ~/wildlife-sprint/keys/debug.keystore -storepass android \
    -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=Android Debug,O=Android,C=US"
  ```

  User `androiddebugkey`, password `android`. It's a debug key only, kept outside the repo.

**Blender connector in Claude Code.** Run `claude mcp list | grep -i blender`.

- If it prints a line, note the server name. If it isn't `blender`, edit
  `mcp__blender` in `docs/plan/sprint/claude-settings.json` in the clone
  from step 4.
- If it prints nothing, the connector is set up somewhere else (for example
  Claude Desktop) but not in Claude Code. If it's in Claude Desktop,
  `claude mcp add-from-claude-desktop` copies it over. Then check again.
- Keep Blender open, with the connector's add-on running, for the whole sprint.

## 3. The geo environment

```
mkdir -p ~/wildlife-sprint/{logs,state,cache}
/opt/homebrew/bin/python3.12 -m venv ~/wildlife-sprint/venv
~/wildlife-sprint/venv/bin/pip install numpy rasterio pyproj shapely pillow
```

The sprint scripts themselves run on macOS's built-in Python 3.9; only the
map tools need this newer one.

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
