#!/usr/bin/env python3
"""CLI: carrega ficheiros de evidência e devolve JSON de análise de reinícios/saúde."""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from stability_events import (
    analyze_stability,
    merge_verdict_flags,
    parse_docker_event_line,
)


def load_jsonl(path: Path) -> list[dict]:
    if not path.is_file():
        return []
    rows = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            rows.append(json.loads(line))
        except json.JSONDecodeError:
            continue
    return rows


def load_events(path: Path) -> list[dict]:
    out = []
    for line in path.read_text(encoding="utf-8").splitlines() if path.is_file() else []:
        ev = parse_docker_event_line(line)
        if ev:
            out.append(ev)
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--events", required=True)
    ap.add_argument("--health", required=True)
    ap.add_argument("--heartbeat", required=True)
    ap.add_argument("--queue-inspect", required=True)
    ap.add_argument("--queue-ids", default="")
    ap.add_argument("--queue-started", type=float, default=0.0)
    ap.add_argument("--oom-delta", type=int, default=0)
    ap.add_argument("--restart-delta-queue", type=int, default=0)
    ap.add_argument("--max-recovery", type=int, default=120)
    args = ap.parse_args()

    events_path = Path(args.events)
    if not events_path.is_file():
        missing_restart = max(0, args.restart_delta_queue)
        payload = {
            "expected_recycles": 0,
            "unexpected_restarts": 0,
            "unknown_restarts": missing_restart,
            "queue_recovery_seconds": None,
            "queue_heartbeat_gap_seconds": None,
            "transient_health_events": 0,
            "persistent_health_failures": 0,
            "event_collection_errors": 1,
            "evidence_complete": missing_restart == 0,
            "queue_recycle_observed": False,
            "queue_recycle_status": "not_observed" if missing_restart == 0 else "observed_unknown",
            "notes": ["ficheiro docker-events ausente"],
            "episodes": [],
        }
        json.dump(payload, sys.stdout, indent=2)
        return 0

    inspect = {}
    insp_path = Path(args.queue_inspect)
    if insp_path.is_file():
        try:
            inspect = json.loads(insp_path.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            inspect = {}

    events = load_events(events_path)
    health_rows = load_jsonl(Path(args.health))
    heartbeat_samples = load_jsonl(Path(args.heartbeat))
    qids = [x.strip() for x in args.queue_ids.split(",") if x.strip()]

    started_map = {}
    for qid in qids:
        started_map[qid] = float(args.queue_started)

    # OOMKilled flag from final inspect if die matched
    result = analyze_stability(
        events=events,
        queue_container_ids=qids,
        queue_started_at=started_map,
        queue_inspect=inspect,
        health_rows=health_rows,
        heartbeat_samples=heartbeat_samples,
        oom_delta=args.oom_delta,
        max_recovery_sec=args.max_recovery,
        restart_delta_queue=args.restart_delta_queue,
    )

    if not events_path.stat().st_size and args.restart_delta_queue:
        result.event_collection_errors += 1
        result.evidence_complete = False

    # enrich episodes with OOM from inspect State when container still exists
    if inspect.get("State", {}).get("OOMKilled"):
        for ep in result.episodes:
            if ep.classification == "unknown":
                ep.oom_killed = True
                ep.classification = "unexpected"
                ep.reasons.append("inspect OOMKilled=true")

    json.dump(merge_verdict_flags(result), sys.stdout, indent=2)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())