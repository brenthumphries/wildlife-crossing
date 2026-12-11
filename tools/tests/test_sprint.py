"""Tests for tools/sprint.py: item choice, the ledger fold, limits and landing."""
import datetime as dt
import json
import os
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
import sprint  # noqa: E402


def plan(*items, freeze=8, decision=7, max_attempts=4):
    return {"repo": "o/r", "release_branch": "release/v0.3.0", "max_attempts": max_attempts,
            "calendar": {"days": 9, "decision_day": decision, "freeze_day": freeze, "cut_day": 9},
            "items": [dict({"phase": "build", "depends_on": [], "prompt": "p.md", "model": "sonnet",
                            "title": i["id"], "track": "t", "tier": 1}, **i) for i in items]}


def ev(kind, iid=None, **kw):
    e = {"event": kind, **kw}
    if iid:
        e["id"] = iid
    return e


class ChooseNext(unittest.TestCase):
    def test_plan_order_and_dependencies(self):
        p = plan({"id": "A"}, {"id": "B", "depends_on": ["A"]}, {"id": "C"})
        item, _ = sprint.choose_next(p, [], 1)
        self.assertEqual(item["id"], "A")
        item, _ = sprint.choose_next(p, [ev("start", "A")], 1)
        self.assertEqual(item["id"], "A")  # interrupted work resumes first
        self.assertTrue(item["resume"])
        item, _ = sprint.choose_next(p, [ev("start", "A"), ev("done", "A")], 1)
        self.assertEqual(item["id"], "B")

    def test_blocked_dependency_blocks_the_chain(self):
        p = plan({"id": "A"}, {"id": "B", "depends_on": ["A"]}, {"id": "C", "depends_on": ["B"]}, {"id": "D"})
        item, implied = sprint.choose_next(p, [ev("blocked", "A", reason="x")], 1)
        self.assertEqual(item["id"], "D")
        self.assertEqual({e["id"] for e in implied}, {"B", "C"})
        self.assertTrue(all(e["event"] == "blocked" for e in implied))

    def test_freeze_cuts_build_items_and_release_items_run(self):
        p = plan({"id": "A"}, {"id": "R", "phase": "release", "depends_on": ["A"], "not_before_day": 8})
        item, _ = sprint.choose_next(p, [], 7)
        self.assertEqual(item["id"], "A")
        item, implied = sprint.choose_next(p, [ev("start", "A")], 8)
        self.assertEqual(item["id"], "R")  # a release item follows a cut dependency
        self.assertEqual(implied[0], {"event": "cut", "id": "A", "reason": "not finished by the freeze (day 8)"})

    def test_decision_item_jumps_the_queue_on_its_day(self):
        p = plan({"id": "A"}, {"id": "Q", "phase": "decision", "not_before_day": 7})
        self.assertEqual(sprint.choose_next(p, [], 6)[0]["id"], "A")
        self.assertEqual(sprint.choose_next(p, [], 7)[0]["id"], "Q")

    def test_requires_decision(self):
        p = plan({"id": "Q", "phase": "decision"}, {"id": "X", "depends_on": ["Q"], "requires_decision": {"3d_default": "yes"}})
        done_q = [ev("done", "Q")]
        self.assertIsNone(sprint.choose_next(p, done_q, 7)[0])  # undecided: wait
        item, _ = sprint.choose_next(p, done_q + [ev("decide", key="3d_default", value="yes")], 7)
        self.assertEqual(item["id"], "X")
        item, implied = sprint.choose_next(p, done_q + [ev("decide", key="3d_default", value="no")], 7)
        self.assertIsNone(item)
        self.assertEqual(implied[0]["event"], "cut")

    def test_attempt_cap(self):
        p = plan({"id": "A"}, {"id": "B"}, max_attempts=2)
        item, implied = sprint.choose_next(p, [ev("start", "A"), ev("start", "A")], 1)
        self.assertEqual(item["id"], "B")
        self.assertEqual(implied[0]["event"], "blocked")

    def test_limited_sessions_do_not_use_up_attempts(self):
        # The 2026-12-09 failure: four 3-second refusals in a row blocked C45.
        p = plan({"id": "A"}, {"id": "B"}, max_attempts=2)
        events = []
        for _ in range(4):
            events += [ev("start", "A"), ev("limited", "A", until="x")]
        item, implied = sprint.choose_next(p, events, 1)
        self.assertEqual(item["id"], "A")
        self.assertTrue(item["resume"])
        self.assertEqual(implied, [])

    def test_reopen_gives_a_fresh_budget_and_resumes(self):
        p = plan({"id": "A"}, {"id": "B", "depends_on": ["A"]}, max_attempts=2)
        events = [ev("start", "A"), ev("start", "A")]
        _, implied = sprint.choose_next(p, events, 1)
        events += implied  # A blocked by the cap, B blocked by A
        self.assertEqual([e["id"] for e in implied], ["A", "B"])
        events += [ev("reopen", "A"), ev("reopen", "B")]
        item, implied = sprint.choose_next(p, events, 1)
        self.assertEqual(item["id"], "A")
        self.assertTrue(item["resume"])  # its pushed work is picked up
        self.assertEqual(implied, [])

    def test_not_before_day(self):
        p = plan({"id": "A", "not_before_day": 3})
        self.assertIsNone(sprint.choose_next(p, [], 2)[0])
        self.assertEqual(sprint.choose_next(p, [], 3)[0]["id"], "A")


class Ledger(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        os.environ["SPRINT_HOME"] = self.tmp.name

    def tearDown(self):
        os.environ.pop("SPRINT_HOME", None)
        self.tmp.cleanup()

    def test_append_and_fold(self):
        sprint.append(ev("start", "A"))
        sprint.append(ev("done", "A", pr=12))
        s = sprint.item_states(sprint.read_ledger())
        self.assertEqual(s["A"], {"status": "done", "attempts": 1, "reason": None, "pr": 12, "started": True})

    def test_status_markdown_lists_every_item(self):
        p = plan({"id": "A"}, {"id": "B"})
        md = sprint.status_markdown(p, [ev("done", "A", pr=3)], 2)
        self.assertIn("| A A | t | 1 | done | #3 |", md)
        self.assertIn("| B B | t | 1 | open |", md)
        self.assertIn("Day 2 of 9", md)


class Limits(unittest.TestCase):
    def test_parse_limit(self):
        self.assertIsNone(sprint.parse_limit("all good", 1000))
        self.assertEqual(sprint.parse_limit("Claude AI usage limit reached|1900000000", 1000), 1900000060)
        self.assertEqual(sprint.parse_limit("rate limited, try later", 1000), 1000 + sprint.DEFAULT_LIMIT_BACKOFF)

    def test_parse_stated_reset_time(self):
        from zoneinfo import ZoneInfo
        chi = ZoneInfo("America/Chicago")
        at = lambda *a: dt.datetime(*a, tzinfo=chi).timestamp()
        msg = "You've hit your 5-hour limit · resets 8am (America/Chicago)"
        # 07:31 -> 08:00 today, plus the margin
        self.assertEqual(sprint.parse_limit(msg, at(2026, 12, 9, 7, 31)), at(2026, 12, 9, 8, 0) + sprint.RESET_MARGIN)
        # 22:00 -> 08:00 tomorrow
        self.assertEqual(sprint.parse_limit(msg, at(2026, 12, 9, 22, 0)), at(2026, 12, 10, 8, 0) + sprint.RESET_MARGIN)
        self.assertEqual(sprint.parse_reset("resets 8:30pm (America/Chicago)", at(2026, 12, 9, 12, 0)), at(2026, 12, 9, 20, 30))
        weekly = "You've hit your weekly limit · resets Dec 13, 9pm (America/Chicago)"
        self.assertEqual(sprint.parse_limit(weekly, at(2026, 12, 9, 7, 0)), at(2026, 12, 13, 21, 0) + sprint.RESET_MARGIN)
        # the raw JSON Claude Code writes
        raw = '{"api_error":"usage_limit_reached","result":"You\'ve hit your 5-hour limit \u00b7 resets 8am (America/Chicago)"}'
        self.assertEqual(sprint.parse_limit(raw, at(2026, 12, 9, 7, 31)), at(2026, 12, 9, 8, 0) + sprint.RESET_MARGIN)


class Land(unittest.TestCase):
    def fake_api(self, base="release/v0.3.0", conclusions=("success",), draft=False):
        calls = []

        def api(args):
            calls.append(args)
            if args[0] == "-X":
                return {"merged": True}
            if "/pulls/" in args[0]:
                return {"base": {"ref": base}, "head": {"sha": "abc"}, "draft": draft}
            return {"check_runs": [{"name": f"c{i}", "status": "completed", "conclusion": c}
                                   for i, c in enumerate(conclusions)]}
        return api, calls

    def test_merges_into_release_branch_when_green(self):
        api, calls = self.fake_api()
        self.assertEqual(sprint.land(plan({"id": "A"}), "A", 5, api=api, sleep=lambda s: None), "merged")
        self.assertEqual(calls[-1][:3], ["-X", "PUT", "repos/o/r/pulls/5/merge"])

    def test_refuses_main(self):
        api, calls = self.fake_api(base="main")
        with self.assertRaises(sprint.SprintError):
            sprint.land(plan({"id": "A"}), "A", 5, api=api, sleep=lambda s: None)
        self.assertFalse(any(c[0] == "-X" for c in calls))

    def test_refuses_failed_checks_and_drafts(self):
        api, _ = self.fake_api(conclusions=("success", "failure"))
        with self.assertRaises(sprint.SprintError):
            sprint.land(plan({"id": "A"}), "A", 5, api=api, sleep=lambda s: None)
        api, _ = self.fake_api(draft=True)
        with self.assertRaises(sprint.SprintError):
            sprint.land(plan({"id": "A"}), "A", 5, api=api, sleep=lambda s: None)


class RealPlan(unittest.TestCase):
    def test_the_committed_plan_is_valid_and_every_prompt_exists(self):
        p = sprint.load_plan()
        root = pathlib.Path(sprint.ROOT)
        for item in p["items"]:
            self.assertTrue((root / item["prompt"]).exists(), item["prompt"])

    def test_the_committed_plan_finishes_when_everything_lands(self):
        p = sprint.load_plan()
        events, day = [], 1
        for _ in range(200):
            item, implied = sprint.choose_next(p, events, day)
            events += implied
            if item is None:
                if day >= 9:
                    break
                day += 1
                continue
            if item["id"] == "Q14":
                events.append(ev("decide", key="3d_default", value="yes"))
            events.append(ev("done", item["id"]))
            if day < 7 and all(sprint.item_states(events).get(i["id"], {}).get("status") == "done"
                               for i in p["items"] if i.get("phase", "build") == "build" and "requires_decision" not in i):
                day = 7
        states = sprint.item_states(events)
        self.assertEqual({s["status"] for s in states.values()}, {"done"})
        self.assertEqual(len(states), len(p["items"]))


if __name__ == "__main__":
    unittest.main()
