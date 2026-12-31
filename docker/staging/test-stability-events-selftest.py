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

    def test_queue_recycle_not_observed(self):
        res = analyze_stability(
            events=[],
            queue_container_ids=["cid1"],
            queue_started_at={"cid1": 0.0},
            queue_inspect={"Config": {"Cmd": ["php", "artisan", "queue:work", "--max-time=3600"]}},
            health_rows=[],
            heartbeat_samples=[],
            oom_delta=0,
            restart_delta_queue=0,
        )
        self.assertFalse(res.queue_recycle_observed)
        self.assertEqual(res.queue_recycle_status, "not_observed")
        self.assertEqual(res.unknown_restarts, 0)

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
        hb = [
            {"ts": "1970-01-01T00:58:00Z", "queue_ts": "3500"},
            {"ts": "1970-01-01T00:59:00Z", "queue_ts": "3560"},
            {"ts": "1970-01-01T01:05:00Z", "queue_ts": "NA"},
        ]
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
        self.assertNotEqual(res.queue_heartbeat_gap_seconds, 9999.0)

    def test_never_collected_heartbeat_not_9999(self):
        cid = "cid1"
        hb = [
            {"ts": "1970-01-01T00:58:00Z", "queue_ts": "NA"},
            {"ts": "1970-01-01T01:05:00Z", "queue_ts": "NA"},
        ]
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
        self.assertIsNone(res.queue_heartbeat_gap_seconds)
        self.assertFalse(res.evidence_complete)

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


if __name__ == "__main__":
    unittest.main(verbosity=2)