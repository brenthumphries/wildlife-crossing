#!/usr/bin/env bash
# Run as many sprint items as the current Claude usage window allows, then stop.
#
# launchd calls this every 30 minutes (docs/plan/sprint/com.wildlifecrossing.sprint.plist).
# Most calls exit at once: a run is already going, the STOP file exists, or the
# last run hit a usage limit and its reset time has not come. Otherwise it
# loops: ask tools/sprint.py for the next item, run one fresh `claude -p`
# session on it, and go round again until nothing is ready or a limit is hit.
#
# One session per item keeps each context small and means a crash loses one
# item's progress at most; the item prompt tells Claude to commit and push as
# it goes, and to keep notes, so the next session resumes rather than restarts.
#
# Paths: everything lives under $SPRINT_HOME (default ~/wildlife-sprint):
#   repo/    a dedicated clone on the release branch (not your everyday checkout)
#   state/   the ledger, config, lock and limit marker (tools/sprint.py owns them)
#   logs/    one log per session
#   STOP     touch this file to stop the run after the current session
set -uo pipefail

SPRINT_HOME="${SPRINT_HOME:-$HOME/wildlife-sprint}"
REPO="$SPRINT_HOME/repo"
STATE="$SPRINT_HOME/state"
LOGS="$SPRINT_HOME/logs"
RELEASE_BRANCH="release/v0.3.0"
MAX_SESSIONS_PER_CALL="${MAX_SESSIONS_PER_CALL:-8}"
SESSION_TIMEOUT="${SESSION_TIMEOUT:-4h}"
export SPRINT_HOME SPRINT_RUN=1
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$HOME/bin:$PATH"
# launchd starts with a bare environment and reads no shell profile, so the
# Android SDK and Java 17 that Godot's Android export needs are set here.
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
JAVA_HOME="$(/usr/libexec/java_home -v 17 2>/dev/null || true)"; export JAVA_HOME
mkdir -p "$STATE" "$LOGS"

log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOGS/window.log"; }

[ -e "$SPRINT_HOME/STOP" ] && exit 0

# A usage limit was hit and its reset has not come.
if [ -f "$STATE/limited_until" ]; then
  until=$(cat "$STATE/limited_until" 2>/dev/null || echo 0)
  [ "$(date +%s)" -lt "${until%.*}" ] && exit 0
fi

# One run at a time. mkdir is atomic; macOS has no flock(1).
LOCK="$STATE/lock.d"
if ! mkdir "$LOCK" 2>/dev/null; then
  pid=$(cat "$LOCK/pid" 2>/dev/null || echo "")
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then exit 0; fi
  log "removing stale lock (pid ${pid:-none})"
  rm -rf "$LOCK"; mkdir "$LOCK" || exit 0
fi
echo $$ > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT

cd "$REPO" || { log "no repo at $REPO"; exit 1; }

# Leave nothing behind from a session that was killed mid-item: commit it to
# the item branch it was on, so the next session can pick it up.
branch=$(git rev-parse --abbrev-ref HEAD)
if [ -n "$(git status --porcelain)" ] && [ "$branch" != "$RELEASE_BRANCH" ] && [ "$branch" != "main" ]; then
  git add -A && git commit -q -m "chore(sprint): save interrupted work on $branch" \
    -m "Committed by tools/sprint_window.sh when a session ended mid-item." \
    && git push -q origin "$branch" && log "saved interrupted work on $branch"
fi
git fetch -q origin
git checkout -q "$RELEASE_BRANCH" && git merge -q --ff-only "origin/$RELEASE_BRANCH" || { log "release branch not fast-forwardable"; exit 1; }

if claude --help 2>/dev/null | grep -q '"auto"'; then MODE=auto; else MODE=acceptEdits; fi

for _ in $(seq 1 "$MAX_SESSIONS_PER_CALL"); do
  [ -e "$SPRINT_HOME/STOP" ] && break
  NEXT=$(python3 tools/sprint.py next --json) || { log "sprint.py next failed"; break; }
  ID=$(printf '%s' "$NEXT" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))')
  if [ -z "$ID" ]; then log "nothing ready"; break; fi
  MODEL=$(printf '%s' "$NEXT" | python3 -c 'import json,sys; print(json.load(sys.stdin)["model"])')
  MODEL="${SPRINT_MODEL_OVERRIDE:-$MODEL}"
  RESUME=$(printf '%s' "$NEXT" | python3 -c 'import json,sys; print("yes" if json.load(sys.stdin).get("resume") else "no")')

  python3 tools/sprint.py start "$ID"
  PROMPT_FILE="$STATE/prompt-$ID.md"
  {
    cat docs/plan/sprint/driver.md
    printf '\n\n---\n\n# This session\n\nItem: **%s**. Resume: **%s**. Today is day %s of the sprint.\n\nItem JSON:\n\n```json\n%s\n```\n\n' \
      "$ID" "$RESUME" "$(python3 -c 'import sys; sys.path.insert(0,"tools"); import sprint; print(sprint.current_day())')" "$NEXT"
    cat "docs/plan/sprint/prompts/$ID.md"
  } > "$PROMPT_FILE"

  STAMP=$(date '+%Y%m%d-%H%M%S')
  OUT="$LOGS/$STAMP-$ID.json"
  log "start $ID model=$MODEL mode=$MODE resume=$RESUME"
  gtimeout "$SESSION_TIMEOUT" claude --model "$MODEL" --permission-mode "$MODE" \
    --settings docs/plan/sprint/claude-settings.json \
    --output-format json -p "$(cat "$PROMPT_FILE")" > "$OUT" 2>&1
  rc=$?
  log "end $ID rc=$rc"

  # Back to a clean release branch whatever the session left.
  cur=$(git rev-parse --abbrev-ref HEAD)
  if [ -n "$(git status --porcelain)" ] && [ "$cur" != "$RELEASE_BRANCH" ] && [ "$cur" != "main" ]; then
    git add -A && git commit -q -m "chore(sprint): save unfinished work on $cur" && git push -q origin "$cur"
  fi
  git checkout -q "$RELEASE_BRANCH" 2>/dev/null; git fetch -q origin; git merge -q --ff-only "origin/$RELEASE_BRANCH"

  STATUS=$(python3 tools/sprint.py status | awk -v id="$ID" '$1==id {print $2}')
  UNTIL=$(python3 -c 'import sys,time; sys.path.insert(0,"tools"); import sprint; t=sprint.parse_limit(open(sys.argv[1],errors="replace").read(), time.time()); print("" if t is None else int(t))' "$OUT")

  # Publish the status page on the release branch so it can be read from a phone.
  python3 tools/sprint.py status --markdown > docs/plan/sprint/STATUS.md
  if [ -n "$(git status --porcelain docs/plan/sprint/STATUS.md)" ]; then
    git add docs/plan/sprint/STATUS.md && git commit -q -m "docs(sprint): status after $ID ($STATUS)" && git push -q origin "$RELEASE_BRANCH"
  fi

  if [ -n "$UNTIL" ] && [ "$STATUS" != "done" ]; then
    python3 tools/sprint.py limited --until "$UNTIL" --id "$ID"
    log "usage limit hit during $ID; next try after $(date -r "$UNTIL" '+%a %H:%M')"
    break
  fi
  if [ $rc -eq 124 ]; then log "$ID timed out after $SESSION_TIMEOUT; it will resume"; fi
done
