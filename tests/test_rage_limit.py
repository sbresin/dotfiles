import importlib.util
from importlib.machinery import SourceFileLoader
import json
import sqlite3
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path


def load_rage_limit():
    path = Path(__file__).resolve().parents[1] / "stow" / "dot-local" / "bin" / "rage-limit"
    loader = SourceFileLoader("rage_limit", str(path))
    spec = importlib.util.spec_from_loader("rage_limit", loader)
    assert spec is not None
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


class ClaudeUsageParsingTest(unittest.TestCase):
    def test_parses_legacy_top_level_claude_windows(self):
        rage_limit = load_rage_limit()
        data = {
            "five_hour": {
                "utilization": 25.0,
                "resets_at": "2026-07-07T11:10:00+00:00",
            },
            "seven_day_sonnet": {
                "utilization": 75.0,
                "resets_at": "2026-07-07T12:10:00+00:00",
            },
        }

        now = datetime(2026, 7, 7, 10, 10, tzinfo=timezone.utc)

        windows = rage_limit.parse_claude_windows(data, now=now)

        self.assertEqual(
            [(w.label, w.utilization, w.resets_in_seconds) for w in windows],
            [
                ("5-hour", 25.0, 3600),
                ("Sonnet", 75.0, 7200),
            ],
        )

    def test_parses_new_limits_response_with_scoped_weekly_model(self):
        rage_limit = load_rage_limit()
        data = {
            "five_hour": {
                "utilization": 60.0,
                "resets_at": "2026-07-07T11:10:00+00:00",
            },
            "seven_day": {
                "utilization": 43.0,
                "resets_at": "2026-07-08T05:00:00+00:00",
            },
            "limits": [
                {
                    "kind": "session",
                    "group": "session",
                    "percent": 60,
                    "resets_at": "2026-07-07T11:10:00+00:00",
                },
                {
                    "kind": "weekly_all",
                    "group": "weekly",
                    "percent": 43,
                    "resets_at": "2026-07-08T05:00:00+00:00",
                },
                {
                    "kind": "weekly_scoped",
                    "group": "weekly",
                    "percent": 17,
                    "resets_at": "2026-07-08T05:00:00+00:00",
                    "scope": {
                        "model": {
                            "id": None,
                            "display_name": "Fable",
                        },
                        "surface": None,
                    },
                },
            ],
        }

        now = datetime(2026, 7, 7, 10, 10, tzinfo=timezone.utc)

        windows = rage_limit.parse_claude_windows(data, now=now)

        self.assertEqual(
            [(w.label, w.utilization, w.resets_in_seconds) for w in windows],
            [
                ("5-hour", 60, 3600),
                ("7-day", 43, 67800),
                ("Fable", 17, 67800),
            ],
        )


class CodexUsageParsingTest(unittest.TestCase):
    def test_parses_legacy_primary_and_secondary_codex_windows(self):
        rage_limit = load_rage_limit()
        data = {
            "rate_limit": {
                "primary_window": {
                    "used_percent": 25.0,
                    "reset_after_seconds": 3600,
                },
                "secondary_window": {
                    "used_percent": 75.0,
                    "reset_after_seconds": 604800,
                },
            },
        }

        windows = rage_limit.parse_codex_windows(data)

        self.assertEqual(
            [(w.label, w.utilization, w.resets_in_seconds) for w in windows],
            [
                ("5-hour", 25.0, 3600),
                ("7-day", 75.0, 604800),
            ],
        )

    def test_labels_single_weekly_primary_codex_window_by_duration(self):
        rage_limit = load_rage_limit()
        data = {
            "rate_limit": {
                "primary_window": {
                    "used_percent": 12.0,
                    "reset_after_seconds": 604800,
                },
            },
        }

        windows = rage_limit.parse_codex_windows(data)

        self.assertEqual(
            [(w.label, w.utilization, w.resets_in_seconds) for w in windows],
            [
                ("7-day", 12.0, 604800),
            ],
        )

    def test_labels_single_weekly_primary_codex_window_with_less_than_five_days_remaining(self):
        rage_limit = load_rage_limit()
        data = {
            "rate_limit": {
                "primary_window": {
                    "used_percent": 12.0,
                    "reset_after_seconds": 4 * 86400,
                },
            },
        }

        windows = rage_limit.parse_codex_windows(data)

        self.assertEqual(
            [(w.label, w.utilization, w.resets_in_seconds) for w in windows],
            [
                ("7-day", 12.0, 4 * 86400),
            ],
        )

    def test_labels_single_short_primary_codex_window_as_five_hour(self):
        rage_limit = load_rage_limit()
        data = {
            "rate_limit": {
                "primary_window": {
                    "used_percent": 12.0,
                    "reset_after_seconds": 18000,
                },
            },
        }

        windows = rage_limit.parse_codex_windows(data)

        self.assertEqual(
            [(w.label, w.utilization, w.resets_in_seconds) for w in windows],
            [
                ("5-hour", 12.0, 18000),
            ],
        )


def _iso(dt):
    return dt.isoformat()


class ClaudeUsageCacheTest(unittest.TestCase):
    def setUp(self):
        self.rage_limit = load_rage_limit()
        self.tmp = tempfile.TemporaryDirectory()
        self.rage_limit.CLAUDE_CACHE_PATH = Path(self.tmp.name) / "claude-usage.json"
        self.rage_limit.get_claude_token = lambda: "token"
        self.now = datetime.now(timezone.utc)
        self.calls = 0

    def tearDown(self):
        self.tmp.cleanup()

    def _response(self):
        return {
            "five_hour": {"utilization": 36.0, "resets_at": _iso(self.now + timedelta(hours=2))},
            "seven_day": {"utilization": 42.0, "resets_at": _iso(self.now + timedelta(days=1))},
        }

    def _write_cache(self, data, age_seconds):
        self.rage_limit.CLAUDE_CACHE_PATH.write_text(json.dumps({
            "fetched_at": self.now.timestamp() - age_seconds,
            "data": data,
        }))

    def _ok(self, token):
        self.calls += 1
        return self._response()

    def _fail(self, token):
        self.calls += 1
        raise RuntimeError("HTTP Error 429: Too Many Requests")

    def test_success_writes_cache(self):
        self.rage_limit._request_claude_usage = self._ok

        usage = self.rage_limit.fetch_claude_usage()

        self.assertIsNone(usage.error)
        self.assertFalse(usage.stale)
        self.assertEqual([w.label for w in usage.windows], ["5-hour", "7-day"])
        cached = json.loads(self.rage_limit.CLAUDE_CACHE_PATH.read_text())
        self.assertEqual(cached["data"], self._response())

    def test_fresh_cache_skips_request(self):
        self._write_cache(self._response(), age_seconds=60)
        self.rage_limit._request_claude_usage = self._ok

        usage = self.rage_limit.fetch_claude_usage()

        self.assertEqual(self.calls, 0)
        self.assertFalse(usage.stale)
        self.assertEqual([w.utilization for w in usage.windows], [36.0, 42.0])

    def test_failure_falls_back_to_stale_cache(self):
        self._write_cache(self._response(), age_seconds=3600)
        self.rage_limit._request_claude_usage = self._fail

        usage = self.rage_limit.fetch_claude_usage()

        self.assertEqual(self.calls, 1)
        self.assertIsNone(usage.error)
        self.assertTrue(usage.stale)
        self.assertIn("429", usage.stale_reason)
        self.assertEqual([w.utilization for w in usage.windows], [36.0, 42.0])

    def test_stale_cache_drops_windows_that_already_reset(self):
        data = self._response()
        data["five_hour"]["resets_at"] = _iso(self.now - timedelta(minutes=5))
        self._write_cache(data, age_seconds=3600)
        self.rage_limit._request_claude_usage = self._fail

        usage = self.rage_limit.fetch_claude_usage()

        self.assertEqual([w.label for w in usage.windows], ["7-day"])

    def test_failure_without_cache_reports_error(self):
        self.rage_limit._request_claude_usage = self._fail

        usage = self.rage_limit.fetch_claude_usage()

        self.assertIn("429", usage.error)
        self.assertEqual(usage.windows, [])

    def test_stale_marker_in_json_and_human_output(self):
        stale = self.rage_limit.ProviderUsage(
            name="Claude",
            windows=[self.rage_limit.UsageWindow("5-hour", 36.0, 3600)],
            stale=True,
            stale_reason="HTTP Error 429",
        )

        self.assertEqual(json.loads(self.rage_limit.format_json([stale]))["text"], "C:36%(1h00m)*")
        self.assertIn("stale", self.rage_limit.format_human([stale]))


class ReadAuthTest(unittest.TestCase):
    def test_picks_newest_credential_like_opencode(self):
        rage_limit = load_rage_limit()
        with tempfile.TemporaryDirectory() as tmp:
            db = Path(tmp) / "opencode.db"
            conn = sqlite3.connect(db)
            conn.execute(
                "CREATE TABLE credential (id text, integration_id text, value text, "
                "active integer, time_created integer, time_updated integer)"
            )
            rows = [
                ("old", json.dumps({"type": "oauth", "access": "old"}), 1, 1, 99),
                ("new", json.dumps({"type": "oauth", "access": "new"}), 0, 2, 2),
            ]
            for cid, value, active, created, updated in rows:
                conn.execute(
                    "INSERT INTO credential VALUES (?, 'anthropic', ?, ?, ?, ?)",
                    (cid, value, active, created, updated),
                )
            conn.commit()
            conn.close()
            rage_limit.DB_PATH = db

            self.assertEqual(rage_limit.read_auth("anthropic")["access"], "new")


if __name__ == "__main__":
    unittest.main()
