#!/usr/bin/env python3
"""Pick, record and land the items of an unattended release sprint.

The v0.3.0 sprint runs on the Mac with nobody watching. A launchd job calls
tools/sprint_window.sh every 30 minutes; that script asks this one which item
is next, starts one `claude -p` session for it, and stops when Claude hits a
usage limit. Everything that must be right every time lives here, in plain
Python with tests, rather than in a prompt:

  - which item runs next (plan order, dependencies, day gates, decisions,
    an attempt cap so one stuck item cannot eat the week);
  - the ledger of what happened (append-only JSON lines outside the repo);
  - landing a pull request, which refuses any base but the release branch.

State lives in $SPRINT_HOME/state (default ~/wildlife-sprint/state), never in
the repository, so a reset or a branch switch cannot lose it.

Commands:
  init --start YYYY-MM-DD     set day 1 and validate the plan
  preflight                   check the Mac has everything the run needs
  next [--json]               the next item to run, or nothing
  start|done|block|cut ID     record an event (block/cut need --reason)
  decide KEY VALUE            record a decision (e.g. 3d_default yes)
  limited [--until EPOCH] [--id ITEM]  record a usage limit (ITEM gets its attempt back)
  status [--markdown]         every item's state
  land ID --pr N              wait for checks, merge into the release branch
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
PLAN = ROOT / "docs/plan/sprint/v0.3.0.json"
TERMINAL = {"done", "blocked", "cut"}
DEFAULT_LIMIT_BACKOFF = 30 * 60


class SprintError(Exception):
    pass


def sprint_home() -> pathlib.Path:
    return pathlib.Path(os.environ.get("SPRINT_HOME", pathlib.Path.home() / "wildlife-sprint"))


def state_dir() -> pathlib.Path:
    d = sprint_home() / "state"
    d.mkdir(parents=True, exist_ok=True)
    return d


def load_plan(path: pathlib.Path = PLAN) -> dict:
    plan = json.loads(path.read_text(encoding="utf-8"))
    validate_plan(plan)
    return plan


def validate_plan(plan: dict) -> None:
    ids = [i["id"] for i in plan["items"]]
    if len(ids) != len(set(ids)):
        raise SprintError("duplicate item ids in the plan")
    known = set(ids)
    for item in plan["items"]:
        for dep in item.get("depends_on", []):
            if dep not in known:
                raise SprintError(f"{item['id']} depends on unknown item {dep}")
        if item.get("phase", "build") not in {"build", "decision", "release"}:
            raise SprintError(f"{item['id']} has an unknown phase")
        if not item.get("prompt"):
            raise SprintError(f"{item['id']} has no prompt")


# --- ledger -----------------------------------------------------------------

def ledger_path() -> pathlib.Path:
    return state_dir() / "ledger.jsonl"


def now() -> dt.datetime:
    return dt.datetime.now().astimezone()


def append(event: dict) -> dict:
    event = {"at": now().isoformat(timespec="seconds"), **event}
    with ledger_path().open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(event) + "\n")
    return event


def read_ledger() -> list[dict]:
    p = ledger_path()
    if not p.exists():
        return []
    out = []
    for line in p.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line:
            out.append(json.loads(line))
    return out


def item_states(events: list[dict]) -> dict[str, dict]:
    """Fold the ledger into {id: {"status", "attempts", "reason", "pr"}}."""
    states: dict[str, dict] = {}
    for e in events:
        iid = e.get("id")
        if not iid:
            continue
        s = states.setdefault(iid, {"status": "open", "attempts": 0, "reason": None, "pr": None})
        kind = e["event"]
        if kind == "start":
            s["attempts"] += 1
            s["started"] = True
            if s["status"] not in TERMINAL:
                s["status"] = "in_progress"
        elif kind in TERMINAL:
            s["status"] = kind
            s["reason"] = e.get("reason")
            s["pr"] = e.get("pr", s["pr"])
        elif kind == "limited":
            # A session cut short by a usage limit is not the item's fault: it
            # gives its attempt back, so limits alone can never hit the cap.
            s["attempts"] = max(0, s["attempts"] - 1)
        elif kind == "reopen":
            # A reopen is a deliberate fresh start: a new attempt budget. Work
            # already pushed is kept, so the next session still resumes it.
            s["status"] = "open"
            s["attempts"] = 0
            s["reason"] = None
    return states


def decisions(events: list[dict]) -> dict[str, str]:
    return {e["key"]: e["value"] for e in events if e.get("event") == "decide"}


def config() -> dict:
    p = state_dir() / "config.json"
    if not p.exists():
        raise SprintError("sprint not initialised: run tools/sprint.py init --start YYYY-MM-DD")
    return json.loads(p.read_text(encoding="utf-8"))


def day_number(start: dt.date, today: dt.date) -> int:
    return (today - start).days + 1


# --- choosing the next item ---------------------------------------------------

def choose_next(plan: dict, events: list[dict], day: int) -> tuple[dict | None, list[dict]]:
    """Return (item to run or None, events this choice implies).

    Implied events are cuts and blocks that follow from the rules (freeze day,
    a blocked dependency, a decision that rules an item out, the attempt cap).
    The caller appends them, so the ledger records why an item never ran.
    """
    cal = plan["calendar"]
    states = item_states(events)
    decided = decisions(events)
    implied: list[dict] = []

    def status(iid: str) -> str:
        return states.get(iid, {}).get("status", "open")

    def mark(iid: str, kind: str, reason: str) -> None:
        implied.append({"event": kind, "id": iid, "reason": reason})
        states.setdefault(iid, {"status": "open", "attempts": 0, "reason": None, "pr": None})
        states[iid]["status"] = kind
        states[iid]["reason"] = reason

    items = plan["items"]

    # Settle everything the rules decide before picking. Repeat until stable,
    # because one block can block a chain of dependants.
    changed = True
    while changed:
        changed = False
        for item in items:
            iid = item["id"]
            if status(iid) in TERMINAL:
                continue
            phase = item.get("phase", "build")
            if phase == "build" and day >= cal["freeze_day"]:
                mark(iid, "cut", f"not finished by the freeze (day {cal['freeze_day']})")
                changed = True
                continue
            if states.get(iid, {}).get("attempts", 0) >= plan.get("max_attempts", 4):
                mark(iid, "blocked", "attempt cap reached without a result")
                changed = True
                continue
            for key, want in item.get("requires_decision", {}).items():
                if key in decided and decided[key] != want:
                    mark(iid, "cut", f"decision {key}={decided[key]}")
                    changed = True
                    break
            if status(iid) in TERMINAL:
                continue
            for dep in item.get("depends_on", []):
                ds = status(dep)
                # A release item may follow a cut dependency (it reports the cut);
                # a build item may not build on work that does not exist.
                if ds == "blocked" or (ds == "cut" and phase == "build"):
                    mark(iid, "blocked" if ds == "blocked" else "cut", f"dependency {dep} is {ds}")
                    changed = True
                    break

    def ready(item: dict) -> bool:
        iid = item["id"]
        if status(iid) in TERMINAL:
            return False
        if item.get("not_before_day") and day < item["not_before_day"]:
            return False
        for key in item.get("requires_decision", {}):
            if key not in decided:
                return False
        for dep in item.get("depends_on", []):
            if status(dep) not in TERMINAL:
                return False
            if status(dep) != "done" and item.get("phase", "build") == "build":
                return False
        return True

    # 1. Finish what was interrupted.
    for item in items:
        if status(item["id"]) == "in_progress" and ready(item):
            return {**item, "resume": True}, implied
    # 2. On or after its day, the decision item goes first.
    for item in items:
        if item.get("phase") == "decision" and ready(item):
            return {**item, "resume": False}, implied
    # 3. Plan order. A reopened item that ran before resumes its pushed work.
    for item in items:
        if ready(item):
            return {**item, "resume": bool(states.get(item["id"], {}).get("started"))}, implied
    return None, implied


def limited_until() -> float:
    p = state_dir() / "limited_until"
    try:
        return float(p.read_text().strip())
    except (OSError, ValueError):
        return 0.0


LIMIT_PATTERN = re.compile(r"usage.?limit|limit.?reached|hit your [\w -]{0,20}limit|rate.?limit|resets? (at|in)\b", re.I)
EPOCH_PATTERN = re.compile(r"\|(\d{10})\b")
# "resets 8am (America/Chicago)", "resets 8:30pm", "resets Dec 13, 9pm (Europe/London)"
RESET_PATTERN = re.compile(
    r"resets\s+(?:at\s+)?(?:(?P<mon>[A-Z][a-z]{2})\s+(?P<day>\d{1,2}),?\s+(?:at\s+)?)?"
    r"(?P<h>\d{1,2})(?::(?P<m>\d{2}))?\s*(?P<ap>am|pm)\b(?:\s*\((?P<tz>[A-Za-z_]+(?:/[A-Za-z_+-]+)+)\))?",
    re.I)
MONTHS = {m: i for i, m in enumerate(["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug",
                                       "sep", "oct", "nov", "dec"], 1)}
RESET_MARGIN = 120  # seconds after the stated reset before trying again


def parse_reset(text: str, now_epoch: float) -> float | None:
    """Return the epoch of a stated reset time ("resets 8am (America/Chicago)"), or None."""
    m = RESET_PATTERN.search(text)
    if not m:
        return None
    tz = None
    if m.group("tz"):
        try:
            from zoneinfo import ZoneInfo
            tz = ZoneInfo(m.group("tz"))
        except Exception:
            tz = None
    now_local = dt.datetime.fromtimestamp(now_epoch, tz) if tz else dt.datetime.fromtimestamp(now_epoch)
    hour = int(m.group("h")) % 12 + (12 if m.group("ap").lower() == "pm" else 0)
    minute = int(m.group("m") or 0)
    if m.group("mon"):
        month = MONTHS.get(m.group("mon").lower())
        if not month:
            return None
        when = now_local.replace(month=month, day=int(m.group("day")), hour=hour, minute=minute,
                                 second=0, microsecond=0)
        if when < now_local - dt.timedelta(days=1):
            when = when.replace(year=when.year + 1)
    else:
        when = now_local.replace(hour=hour, minute=minute, second=0, microsecond=0)
        if when <= now_local:
            when += dt.timedelta(days=1)
    return when.timestamp()


def parse_limit(text: str, now_epoch: float) -> float | None:
    """If text reports a usage limit, return when to try again (epoch seconds)."""
    if not LIMIT_PATTERN.search(text):
        return None
    m = EPOCH_PATTERN.search(text)
    if m and float(m.group(1)) > now_epoch:
        return float(m.group(1)) + 60
    reset = parse_reset(text, now_epoch)
    if reset is not None and reset > now_epoch:
        return reset + RESET_MARGIN
    return now_epoch + DEFAULT_LIMIT_BACKOFF


# --- landing ----------------------------------------------------------------

def gh_json(args: list[str]) -> object:
    out = subprocess.run(["gh", "api", *args], check=True, capture_output=True, text=True).stdout
    return json.loads(out) if out.strip() else {}


def land(plan: dict, item_id: str, pr: int, *, timeout_s: int = 45 * 60, poll_s: int = 60,
         api=gh_json, sleep=time.sleep) -> str:
    """Wait for every check on the PR's head to pass, then merge it.

    Refuses any base but the release branch. Returns "merged", or raises.
    """
    repo, branch = plan["repo"], plan["release_branch"]
    info = api([f"repos/{repo}/pulls/{pr}"])
    base = info["base"]["ref"]
    if base != branch:
        raise SprintError(f"refusing to land PR #{pr}: base is {base!r}, not {branch!r}")
    if info.get("draft"):
        raise SprintError(f"PR #{pr} is a draft; a draft is never landed")
    sha = info["head"]["sha"]
    waited = 0
    while True:
        runs = api([f"repos/{repo}/commits/{sha}/check-runs?per_page=100"]).get("check_runs", [])
        if runs and all(r["status"] == "completed" for r in runs):
            bad = [r["name"] for r in runs if r["conclusion"] not in {"success", "neutral", "skipped"}]
            if bad:
                raise SprintError(f"checks failed on PR #{pr}: {', '.join(bad)}")
            break
        if waited >= timeout_s:
            raise SprintError(f"checks on PR #{pr} did not finish in {timeout_s // 60} min")
        sleep(poll_s)
        waited += poll_s
    api(["-X", "PUT", f"repos/{repo}/pulls/{pr}/merge", "-f", "merge_method=merge"])
    return "merged"


# --- preflight ----------------------------------------------------------------

def sprint_env() -> dict:
    """The environment tools/sprint_window.sh gives sessions (launchd reads no profile)."""
    env = dict(os.environ)
    home = pathlib.Path.home()
    sdk = env.get("ANDROID_HOME") or str(home / "Library/Android/sdk")
    env["ANDROID_HOME"] = env["ANDROID_SDK_ROOT"] = sdk
    extra = [f"{sdk}/platform-tools", f"{sdk}/emulator", f"{sdk}/cmdline-tools/latest/bin",
             "/opt/homebrew/bin", "/usr/local/bin", str(home / ".local/bin")]
    env["PATH"] = os.pathsep.join(extra + [env.get("PATH", "")])
    try:
        jh = subprocess.run(["/usr/libexec/java_home", "-v", "17"], capture_output=True, text=True, timeout=10)
        if jh.returncode == 0:
            env["JAVA_HOME"] = jh.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        pass
    return env


def preflight_checks() -> list[tuple[str, bool, str]]:
    env = sprint_env()
    def run(cmd: list[str]) -> tuple[bool, str]:
        try:
            p = subprocess.run(cmd, capture_output=True, text=True, timeout=60, env=env)
            return p.returncode == 0, p.stdout + p.stderr
        except (OSError, subprocess.TimeoutExpired) as exc:
            return False, str(exc)

    out = []
    # (label, command, text the output must contain; "" means exit code only)
    for name, cmd, want in [
        ("godot 4.6.3 on PATH", ["godot", "--version"], "4.6.3"),
        ("claude on PATH", ["claude", "--version"], ""),
        ("gh signed in", ["gh", "auth", "status"], ""),
        ("Xcode", ["xcodebuild", "-version"], "Xcode"),
        ("iOS simulator runtime", ["xcrun", "simctl", "list", "devices", "available"], "iPhone"),
        ("Java 17", ["java", "-version"], "17"),
        ("adb", ["adb", "version"], ""),
        ("Android emulator with an AVD", ["emulator", "-list-avds"], ""),
        ("gtimeout (brew coreutils)", ["gtimeout", "--version"], ""),
        ("Blender connector in Claude Code", ["claude", "mcp", "list"], "lender"),
    ]:
        ok, text = run(cmd)
        if ok and want:
            ok = want in text
        if ok and name.startswith("Android"):
            ok = bool(text.strip())
        first = text.strip().splitlines()[0] if text.strip() else ""
        out.append((name, ok, first[:100]))
    tmpl = pathlib.Path.home() / "Library/Application Support/Godot/export_templates/4.6.3.stable"
    out.append(("Godot 4.6.3 export templates", tmpl.is_dir(), str(tmpl)))
    py = sprint_home() / "venv/bin/python"
    out.append(("geo venv, Python 3.10+ (numpy, rasterio, pyproj)", py.exists() and subprocess.run(
        [str(py), "-c", "import sys, numpy, rasterio, pyproj; assert sys.version_info >= (3, 10)"],
        capture_output=True).returncode == 0, str(py)))
    free_gb = shutil.disk_usage(str(sprint_home() if sprint_home().exists() else pathlib.Path.home())).free / 1e9
    out.append(("40 GB free disk", free_gb >= 40, f"{free_gb:.0f} GB free"))
    try:
        cfg = config()
        out.append(("sprint initialised", True, f"day 1 = {cfg['start']}"))
    except SprintError as exc:
        out.append(("sprint initialised", False, str(exc)))
    return out


# --- status -------------------------------------------------------------------

def status_rows(plan: dict, events: list[dict]) -> list[dict]:
    states = item_states(events)
    rows = []
    for item in plan["items"]:
        s = states.get(item["id"], {"status": "open", "attempts": 0, "reason": None, "pr": None})
        rows.append({"id": item["id"], "title": item["title"], "track": item["track"],
                     "tier": item["tier"], **s})
    return rows


def status_markdown(plan: dict, events: list[dict], day: int | None) -> str:
    rows = status_rows(plan, events)
    counts: dict[str, int] = {}
    for r in rows:
        counts[r["status"]] = counts.get(r["status"], 0) + 1
    head = f"Day {day} of {plan['calendar']['days']}" if day else "Not started"
    lines = [
        "---", "title: v0.3.0 sprint status", f"date: {now().date().isoformat()}",
        "tags: [sprint, status]", "status: active", "---", "",
        "# v0.3.0 sprint status", "",
        f"{head}. Written by tools/sprint.py at {now().isoformat(timespec='minutes')}. "
        + ", ".join(f"{v} {k.replace('_', ' ')}" for k, v in sorted(counts.items())) + ".", "",
        "| Item | Track | Tier | Status | PR | Note |", "|---|---|---|---|---|---|",
    ]
    for r in rows:
        pr = f"#{r['pr']}" if r["pr"] else ""
        note = (r["reason"] or "").replace("|", "/")
        lines.append(f"| {r['id']} {r['title']} | {r['track']} | {r['tier']} | {r['status'].replace('_', ' ')} | {pr} | {note} |")
    d = decisions(events)
    if d:
        lines += ["", "Decisions: " + ", ".join(f"{k} = {v}" for k, v in d.items()) + "."]
    return "\n".join(lines) + "\n"


# --- CLI ------------------------------------------------------------------------

def current_day() -> int:
    return day_number(dt.date.fromisoformat(config()["start"]), now().date())


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("init"); p.add_argument("--start", required=True)
    sub.add_parser("preflight")
    p = sub.add_parser("next"); p.add_argument("--json", action="store_true")
    for name in ("start", "done", "block", "cut", "reopen"):
        p = sub.add_parser(name); p.add_argument("id"); p.add_argument("--reason"); p.add_argument("--pr", type=int)
    p = sub.add_parser("decide"); p.add_argument("key"); p.add_argument("value")
    p = sub.add_parser("limited"); p.add_argument("--until", type=float); p.add_argument("--id")
    p = sub.add_parser("status"); p.add_argument("--markdown", action="store_true")
    p = sub.add_parser("land"); p.add_argument("id"); p.add_argument("--pr", type=int, required=True)
    args = ap.parse_args(argv)
    plan = load_plan()
    ids = {i["id"] for i in plan["items"]}

    try:
        if args.cmd == "init":
            dt.date.fromisoformat(args.start)
            (state_dir() / "config.json").write_text(json.dumps({"start": args.start}) + "\n")
            print(f"day 1 = {args.start}; freeze on day {plan['calendar']['freeze_day']}, cut on day {plan['calendar']['cut_day']}")
        elif args.cmd == "preflight":
            results = preflight_checks()
            for name, ok, detail in results:
                print(f"{'ok  ' if ok else 'FAIL'}  {name}  ({detail})")
            return 0 if all(ok for _, ok, _ in results) else 1
        elif args.cmd == "next":
            if (sprint_home() / "STOP").exists():
                print("" if not args.json else "{}")
                return 0
            item, implied = choose_next(plan, read_ledger(), current_day())
            for e in implied:
                append(e)
            if args.json:
                print(json.dumps(item or {}))
            else:
                print(f"{item['id']} {item['title']}" + (" (resume)" if item and item["resume"] else "") if item else "nothing ready")
        elif args.cmd in {"start", "done", "block", "cut", "reopen"}:
            if args.id not in ids:
                raise SprintError(f"unknown item {args.id}")
            if args.cmd in {"block", "cut"} and not args.reason:
                raise SprintError(f"{args.cmd} needs --reason")
            kind = {"block": "blocked"}.get(args.cmd, args.cmd)
            e = {"event": kind, "id": args.id}
            if args.reason:
                e["reason"] = args.reason
            if args.pr:
                e["pr"] = args.pr
            append(e)
        elif args.cmd == "decide":
            append({"event": "decide", "key": args.key, "value": args.value})
        elif args.cmd == "limited":
            until = args.until or time.time() + DEFAULT_LIMIT_BACKOFF
            (state_dir() / "limited_until").write_text(f"{until:.0f}\n")
            e = {"event": "limited", "until": dt.datetime.fromtimestamp(until).astimezone().isoformat(timespec="minutes")}
            if args.id:
                if args.id not in ids:
                    raise SprintError(f"unknown item {args.id}")
                e["id"] = args.id
            append(e)
        elif args.cmd == "status":
            try:
                day = current_day()
            except SprintError:
                day = None
            if args.markdown:
                print(status_markdown(plan, read_ledger(), day), end="")
            else:
                for r in status_rows(plan, read_ledger()):
                    print(f"{r['id']:4} {r['status']:12} {r['title']}" + (f"  [{r['reason']}]" if r["reason"] else ""))
        elif args.cmd == "land":
            if args.id not in ids:
                raise SprintError(f"unknown item {args.id}")
            land(plan, args.id, args.pr)
            append({"event": "done", "id": args.id, "pr": args.pr})
            print(f"landed #{args.pr}; {args.id} done")
    except SprintError as exc:
        print(f"sprint: {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
