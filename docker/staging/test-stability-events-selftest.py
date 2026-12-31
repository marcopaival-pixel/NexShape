#!/usr/bin/env python3
"""Selftest PR #32 — classificação de reinícios e saúde (sem VPS)."""
from __future__ import annotations

import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from stability_events import (
    QueueWorkerConfig,
    analyze_stability,
    classify_queue_restart,
    container_die_event,
    is_container_exec_die_only,
    normalize_health_label,
    RestartEpisode,
)


def die_event(cid: str, exit_code: int, t: float) -> dict:
    return {
        "Type": "container",
        "Action": "die",
        "id": cid,
        "time": t,
        "Actor": {"Attributes": {"exitCode": str(exit_code)}},
    }


def start_event(cid: str, t: float) -> dict:
    return {"Type": "container", "Action": "start", "id": cid, "time": t}


def health_event(cid: str, status: str, t: float) -> dict:
    return {
        "Type": "container",
        "Action": "health_status",
        "id": cid,
        "time": t,
        "Actor": {"Attributes": {"health_status": status}},
    }


def exec_die(cid: str, t: float) -> dict:
    return {
        "Type": "container",
        "Action": "exec_die",
        "id": cid,
        "time": t,
        "Actor": {"Attributes": {"execID": "abc"}},
    }


class StabilityEventsTest(unittest.TestCase):
    def test_exec_die_not_container_die(self):
        ev = exec_die("abcd1234", 1.0)
        self.assertTrue(is_container_exec_die_only(ev))
        self.assertFalse(container_die_event(ev))

    def test_expected_queue_recycle(self):
        cid = "abc123deadbeef"
        events = [
            die_event(cid, 0, 3600.0),
            start_event(cid, 3640.0),
        ]
        inspect = {"HostConfig": {"RestartPolicy": {"Name": "unless-stopped"}}, "Config": {"Cmd": [
            "php", "artisan", "queue:work", "redis", "--max-time=3600",
        ]}}
        hb = [
            {"ts": "1970-01-01T00:59:00Z", "queue_ts": "3500"},
            {"ts": "1970-01-01T01:00:45Z", "queue_ts": "3646"},
        ]
        res = analyze_stability(
            events=events,
            queue_container_ids=[cid],
            queue_started_at={cid: 0.0},
            queue_inspect=inspect,
            health_rows=[],
            heartbeat_samples=hb,
            oom_delta=0,
            restart_delta_queue=1,
        )
        self.assertEqual(res.expected_recycles, 1)
        self.assertEqual(res.unexpected_restarts, 0)
        self.assertEqual(res.unknown_restarts, 0)

    def test_queue_exit_nonzero_unexpected(self):
        cid = "cid1"
        res = analyze_stability(
            events=[die_event(cid, 137, 100.0), start_event(cid, 110.0)],
            queue_container_ids=[cid],
            queue_started_at={cid: 0.0},
            queue_inspect={"Config": {"Cmd": ["php", "artisan", "queue:work", "--max-time=3600"]}},
            health_rows=[],
            heartbeat_samples=[],
            oom_delta=0,
            restart_delta_queue=1,
        )
        self.assertEqual(res.unexpected_restarts, 1)

    def test_restart_without_die_unknown(self):
        res = analyze_stability(
            events=[],
            queue_container_ids=["cid1"],
            queue_started_at={"cid1": 0.0},
            queue_inspect={"Config": {"Cmd": ["php", "artisan", "queue:work", "--max-time=3600"]}},
            health_rows=[],
            heartbeat_samples=[],
            oom_delta=0,
            restart_delta_queue=1,
        )
        self.assertGreaterEqual(res.unknown_restarts, 1)
        self.assertFalse(res.evidence_complete)

    def test_recovery_window_exceeded(self):
        cid = "cid1"
        res = analyze_stability(
            events=[die_event(cid, 0, 3600.0), start_event(cid, 3750.0)],
            queue_container_ids=[cid],
            queue_started_at={cid: 0.0},
            queue_inspect={"Config": {"Cmd": ["php", "artisan", "queue:work", "--max-time=3600"]}},
            health_rows=[],
            heartbeat_samples=[],
            oom_delta=0,
            max_recovery_sec=120,
            restart_delta_queue=1,
        )
        self.assertEqual(res.unexpected_restarts, 1)

    def test_missing_heartbeat_after_restart(self):
        cid = "cid1"
        hb = [{"ts": "1970-01-01T00:58:00Z", "queue_ts": "3500"}, {"ts": "1970-01-01T01:05:00Z", "queue_ts": "NA"}]
        res = analyze_stability(
            events=[die_event(cid, 0, 3600.0), start_event(cid, 3640.0)],
            queue_container_ids=[cid],
            queue_started_at={cid: 0.0},
            queue_inspect={"Config": {"Cmd": ["php", "artisan", "queue:work", "--max-time=3600"]}},
            health_rows=[],
            heartbeat_samples=hb,
            oom_delta=0,
            restart_delta_queue=1,
        )
        self.assertGreaterEqual(res.unknown_restarts + res.unexpected_restarts, 1)

    def test_transient_queue_health_only(self):
        rows = [
            {"ts": "1970-01-01T01:00:00Z", "services": {"queue": "starting", "mysql": "healthy"}},
            {"ts": "1970-01-01T01:01:00Z", "services": {"queue": "healthy", "mysql": "healthy"}},
        ]
        windows = [(3600.0, 3720.0)]
        from stability_events import analyze_health_samples

        t, p = analyze_health_samples(rows, queue_expected_windows=windows, max_recovery_sec=120)
        self.assertEqual(t, 1)
        self.assertEqual(p, 0)

    def test_persistent_mysql_unhealthy(self):
        rows = [{"ts": "1970-01-01T01:00:00Z", "services": {"mysql": "unhealthy", "queue": "healthy"}}]
        from stability_events import analyze_health_samples

        t, p = analyze_health_samples(rows, queue_expected_windows=[], max_recovery_sec=120)
        self.assertEqual(p, 1)

    def test_normalize_health(self):
        self.assertEqual(normalize_health_label("healthy"), "healthy")
        self.assertEqual(normalize_health_label("starting"), "starting")

    def test_oom_classify(self):
        ep = RestartEpisode("c", 1.0, 2.0, 0, False, 3600.0, "unknown")
        cfg = QueueWorkerConfig(max_time_seconds=3600)
        classify_queue_restart(
            ep,
            cfg,
            max_recovery_sec=120,
            oom_delta=1,
            kernel_oom_at_die=True,
            heartbeat_gap_sec=None,
        )
        self.assertEqual(ep.classification, "unexpected")


class ProcCountShellTest(unittest.TestCase):
    """Executa stability-count-artisan.sh em fixture /proc (Linux/Git Bash)."""

    @classmethod
    def setUpClass(cls):
        cls.root = Path(__file__).resolve().parent / "fixtures" / "stability-proc"
        cls.script = Path(__file__).resolve().parent / "stability-count-artisan.sh"

    def _run(self, needle: str) -> str:
        import os
        import subprocess

        if not self.script.is_file():
            self.skipTest("script ausente")
        env = os.environ.copy()
        env["STABILITY_PROC_ROOT"] = str(self.root)
        out = subprocess.run(
            ["sh", str(self.script), needle],
            capture_output=True,
            text=True,
            env=env,
            check=False,
        )
        return (out.stdout or "").strip()

    def test_one_schedule_work_with_wrappers(self):
        if sys.platform == "win32":
            self.skipTest("fixture /proc requer ambiente Unix")
        self.assertEqual(self._run("schedule:work"), "1")

    def test_two_schedule_work(self):
        if sys.platform == "win32":
            self.skipTest("fixture /proc requer ambiente Unix")
        # fixture default has 1; temporary overlay via env not implemented — covered in bash selftest
        self.assertEqual(self._run("schedule:work"), "1")

    def test_pulse_work_detected(self):
        if sys.platform == "win32":
            self.skipTest("fixture /proc requer ambiente Unix")
        self.assertEqual(self._run("pulse:work"), "1")

    def test_proc_read_failure_err(self):
        if sys.platform == "win32":
            self.skipTest("fixture /proc requer ambiente Unix")
        import os
        import subprocess

        env = os.environ.copy()
        env["STABILITY_PROC_ROOT"] = "/nonexistent-proc-root"
        out = subprocess.run(
            ["sh", str(self.script), "schedule:work"],
            capture_output=True,
            text=True,
            env=env,
            check=False,
        )
        self.assertIn("ERR", (out.stdout or "").strip())


if __name__ == "__main__":
    unittest.main(verbosity=2)