"""Exercise the installed usage bridge with no live accounts or network."""
import importlib.machinery
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import time
import unittest
from unittest.mock import call, patch


loader = importlib.machinery.SourceFileLoader(
    "nl_usage", str(Path(__file__).parents[1] / "Scripts" / "nl-usage"))
shim = importlib.util.module_from_spec(importlib.util.spec_from_loader("nl_usage", loader))
loader.exec_module(shim)


def login(n, age=0, **fields):
    return {"number": n, "email": f"sample{n}@example.org", "plan": "team",
            "usage": {"fetchedAt": shim.iso_utc(time.time() - age),
                      "windows": [{"label": "5h", "pct": 60}],
                      "bankedResets": [{"kind": "full", "count": n}], **fields}}


class ReadingTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        cache = patch.object(shim, "CACHE", str(Path(directory.name) / "cache.json"))
        cache.start()
        self.addCleanup(cache.stop)

    def test_managed_inventory_stays_with_the_right_login(self):
        accounts = [
            {**login(1), "pinnedTo": ["other"], "plan": "pro"},
            {**login(2, bankedResets=[]), "active": True},
            login(3), login(4, 3600, reloginRequired=True),
        ]
        box = {}
        with patch.object(shim, "codex_json", return_value={"accounts": accounts}) as read:
            shim.fetch_codex(box)
        read.assert_called_once_with("list", "--cached")
        pinned, active, other, revoked = box["rows"]
        self.assertEqual(pinned["usage"]["bankedResets"], [{"kind": "full", "count": 1}])
        self.assertEqual(pinned["seatLabel"], "Pro")
        self.assertFalse(pinned["switchable"] or active["switchable"] or revoked["switchable"])
        self.assertEqual(active["usage"]["bankedResets"], [])
        self.assertTrue(other["switchable"])
        self.assertEqual(other["number"], 103)
        self.assertEqual(other["switchArgs"], ["codex", "switch", "3", "--json"])
        self.assertEqual(other["usage"]["bankedResets"][0]["count"], 3)
        self.assertEqual(revoked["usageStatus"], "relogin_required")
        self.assertIsNone(revoked["usage"])
        self.assertNotIn("bankedResets", revoked["lastGoodUsage"])

    def test_cold_managed_cache_gets_one_read_and_never_switches(self):
        cold = {"accounts": [{"number": 1, "usage": None}]}
        with patch.object(shim, "codex_json", side_effect=[cold, {"accounts": [login(1)]}]) as read:
            row, = shim.cswap_codex_rows()
        self.assertEqual(read.call_args_list, [call("list", "--cached"), call("list")])
        self.assertEqual(row["usage"]["bankedResets"][0]["kind"], "full")

    def test_stale_balance_does_not_survive_timeout(self):
        with patch.object(shim, "codex_json", side_effect=[{"accounts": [login(1, 3600)]}, None]):
            row, = shim.cswap_codex_rows()
        self.assertIsNone(row["usage"])
        self.assertEqual(row["lastGoodUsage"]["fiveHour"]["pct"], 60)
        self.assertNotIn("bankedResets", row["lastGoodUsage"])

    def test_unmanaged_status_never_replays_a_different_logins_balance(self):
        box = {}
        with patch.object(shim, "codex_json", side_effect=[{"accounts": []}, login(1)]) as read:
            shim.fetch_codex(box)
        self.assertEqual(read.call_args_list, [call("list", "--cached"), call("status")])
        self.assertEqual(box["rows"][0]["number"], 99)
        self.assertEqual(box["rows"][0]["usage"]["bankedResets"][0]["count"], 1)
        self.assertNotIn("bankedResets", shim.read_cache()["usage"])
        with patch.object(shim, "codex_json", side_effect=[{"accounts": []}, {"usage": {"error": "timeout"}}]):
            shim.fetch_codex(box)
        self.assertIsNone(box["rows"][0]["usage"])
        self.assertNotIn("bankedResets", box["rows"][0]["lastGoodUsage"])

    def test_unmanaged_revocation_is_visible_without_using_legacy_login(self):
        box = {}
        with patch.object(shim, "codex_json", side_effect=[
            {"accounts": []}, {"usage": {"reloginRequired": True, "error": "401"}}]
        ), patch.object(shim, "legacy_codex_usage") as legacy:
            shim.fetch_codex(box)
        legacy.assert_not_called()
        self.assertEqual(box["rows"][0]["usageStatus"], "relogin_required")
        self.assertIsNone(box["rows"][0]["usage"])

    def test_timed_out_list_cannot_fall_through_to_another_login(self):
        box = {}
        with patch.object(shim.subprocess, "run", side_effect=subprocess.TimeoutExpired("cswap", 6)) as read, \
                patch.object(shim, "legacy_codex_usage") as legacy:
            shim.fetch_codex(box)
        read.assert_called_once()
        legacy.assert_not_called()
        self.assertFalse(box)

    def test_older_cswap_still_shows_meters(self):
        box = {}
        with patch.object(shim, "codex_json", side_effect=[{"accounts": []}, {}]), \
                patch.object(shim, "legacy_codex_usage", return_value={"fiveHour": {"pct": 31}}):
            shim.fetch_codex(box)
        self.assertEqual(box["rows"][0]["usage"], {"fiveHour": {"pct": 31}})

    def test_empty_unknown_and_malformed_inventory(self):
        self.assertEqual(shim.wire_usage({"bankedResets": []})["bankedResets"], [])
        self.assertIsNone(shim.wire_usage({"bankedResets": {}}))
        self.assertIsNone(shim.wire_usage({"error": "failed", "bankedResets": []}))
        old = shim.wire_usage({"windows": [{"label": "7d", "pct": 11}]})
        self.assertNotIn("bankedResets", old)

    def test_business_seats_are_asked_for_and_older_cswap_still_answers(self):
        answer = subprocess.CompletedProcess([], 0, "{}", "")
        refused = subprocess.CompletedProcess(
            [], 2, "", "cswap: error: unrecognized arguments: --include-business")
        plain = [shim.CSWAP, "list", "--json"]
        for replies, commands in (
            ([answer], [plain + ["--include-business"]]),
            ([refused, answer], [plain + ["--include-business"], plain]),
        ):
            with patch.object(shim.subprocess, "run", side_effect=replies) as run:
                self.assertIs(shim.claude_list(time.monotonic() + 5), answer)
            self.assertEqual([c.args[0] for c in run.call_args_list], commands)

    def test_upgrade_message_before_json(self):
        payload = {"accounts": [login(1)]}
        result = subprocess.CompletedProcess([], 0, "upgrade available\n" + json.dumps(payload), "")
        with patch.object(shim.subprocess, "run", return_value=result):
            self.assertEqual(shim.codex_json("list", "--cached"), payload)
