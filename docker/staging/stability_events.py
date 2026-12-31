#!/usr/bin/env python3
"""Análise de eventos Docker e amostras de saúde para test-scheduler-stability (PR #32)."""
from __future__ import annotations

import json
import sys
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Any, Iterable, Optional


def _parse_ts_iso(s: str) -> float:
    if not s:
        return 0.0
    s = s.strip()
    if s.endswith("Z"):
        s = s[:-1] + "+00:00"
    try:
        return datetime.fromisoformat(s).timestamp()
    except ValueError:
        return 0.0


def _event_epoch(ev: dict[str, Any]) -> float:
    if "timeNano" in ev:
        return float(ev["timeNano"]) / 1e9
    if "time" in ev:
        return float(ev["time"])
    return 0.0


def normalize_health_label(raw: str) -> str:
    r = (raw or "").strip().lower()
    if not r:
        return "unknown"
    if r == "healthy":
        return "healthy"
    if r.startswith("starting"):
        return "starting"
    if r.startswith("restarting"):
        return "restarting"
    if r.startswith("unhealthy"):
        return "unhealthy"
    if "exited" in r:
        return "exited"
    if "up" in r and "health" not in r:
        return "healthy"
    return "unknown"


def parse_docker_event_line(line: str) -> Optional[dict[str, Any]]:
    line = line.strip()
    if not line:
        return None
    try:
        return json.loads(line)
    except json.JSONDecodeError:
        return None


def is_container_exec_die_only(ev: dict[str, Any]) -> bool:
    """healthcheck exec_die não encerra o container."""
    action = (ev.get("Action") or "").lower()
    if action == "exec_die":
        return True
    if action == "die" and ev.get("Type") == "container":
        attrs = (ev.get("Actor") or {}).get("Attributes") or {}
        if attrs.get("execID"):
            return True
    return False


def container_die_event(ev: dict[str, Any]) -> bool:
    if (ev.get("Type") or "").lower() != "container":
        return False
    action = (ev.get("Action") or "").lower()
    if action != "die":
        return False
    return not is_container_exec_die_only(ev)


@dataclass
class QueueWorkerConfig:
    max_time_seconds: int = 3600
    restart_policy: str = "unless-stopped"
    command: list[str] = field(default_factory=list)

    @classmethod
    def from_inspect(cls, data: dict[str, Any]) -> "QueueWorkerConfig":
        cfg = cls()
        hc = data.get("HostConfig") or {}
        rp = hc.get("RestartPolicy") or {}
        cfg.restart_policy = rp.get("Name") or "no"
        args = (data.get("Config") or {}).get("Cmd") or []
        cfg.command = [str(x) for x in args]
        for i, tok in enumerate(cfg.command):
            if tok == "--max-time" and i + 1 < len(cfg.command):
                try:
                    cfg.max_time_seconds = int(cfg.command[i + 1])
                except ValueError:
                    pass
                break
            if tok.startswith("--max-time="):
                try:
                    cfg.max_time_seconds = int(tok.split("=", 1)[1])
                except ValueError:
                    pass
                break
        return cfg


@dataclass
class RestartEpisode:
    container_id: str
    die_ts: float
    start_ts: Optional[float]
    exit_code: Optional[int]
    oom_killed: bool
    run_seconds_before: Optional[float]
    classification: str  # expected | unexpected | unknown
    reasons: list[str] = field(default_factory=list)


@dataclass
class AnalysisResult:
    expected_recycles: int = 0
    unexpected_restarts: int = 0
    unknown_restarts: int = 0
    queue_recovery_seconds: Optional[float] = None
    queue_heartbeat_gap_seconds: Optional[float] = None
    transient_health_events: int = 0
    persistent_health_failures: int = 0
    event_collection_errors: int = 0
    evidence_complete: bool = True
    queue_recycle_observed: bool = False
    queue_recycle_status: str = "not_observed"
    episodes: list[RestartEpisode] = field(default_factory=list)
    notes: list[str] = field(default_factory=list)


def _match_container(ev: dict[str, Any], container_ids: set[str]) -> bool:
    cid = (ev.get("id") or (ev.get("Actor") or {}).get("ID") or "").lower()
    if not cid:
        return False
    short = cid[:12]
    for want in container_ids:
        w = want.lower()
        if cid == w or short == w[:12] or cid.startswith(w[:12]):
            return True
    return False


def _die_exit_code(ev: dict[str, Any]) -> Optional[int]:
    attrs = (ev.get("Actor") or {}).get("Attributes") or {}
    raw = attrs.get("exitCode")
    if raw is None or raw == "":
        return None
    try:
        return int(raw)
    except (TypeError, ValueError):
        return None


def classify_queue_restart(
    episode: RestartEpisode,
    cfg: QueueWorkerConfig,
    *,
    max_recovery_sec: int,
    oom_delta: int,
    kernel_oom_at_die: bool,
    heartbeat_gap_sec: Optional[float],
) -> None:
    tol = 120
    mt = cfg.max_time_seconds
    reasons: list[str] = []

    if episode.classification != "unknown":
        return

    if episode.exit_code is None and episode.die_ts == 0:
        episode.classification = "unknown"
        reasons.append("sem evento die no stream")
        episode.reasons.extend(reasons)
        return

    if kernel_oom_at_die or oom_delta > 0:
        episode.classification = "unexpected"
        reasons.append("OOM no encerramento")
        episode.reasons.extend(reasons)
        return

    if episode.oom_killed:
        episode.classification = "unexpected"
        reasons.append("OOMKilled no container")
        episode.reasons.extend(reasons)
        return

    if episode.exit_code not in (0, None):
        episode.classification = "unexpected"
        reasons.append(f"exitCode={episode.exit_code}")
        episode.reasons.extend(reasons)
        return

    run_ok = False
    if episode.run_seconds_before is not None and mt > 0:
        low = max(0, mt - tol)
        high = mt + tol
        run_ok = low <= episode.run_seconds_before <= high

    if episode.start_ts is not None and episode.die_ts > 0:
        recovery = episode.start_ts - episode.die_ts
        if recovery > max_recovery_sec:
            episode.classification = "unexpected"
            reasons.append(f"recuperação {recovery:.0f}s > {max_recovery_sec}s")
            episode.reasons.extend(reasons)
            return
        episode.queue_recovery_placeholder = recovery  # type: ignore

    hb_ok = True
    if heartbeat_gap_sec is not None:
        hb_limit = max(120, max_recovery_sec)
        if heartbeat_gap_sec >= 9999:
            hb_ok = False
            reasons.append("lacuna de heartbeat não mensurável (evidência de coleta)")
        elif heartbeat_gap_sec > hb_limit:
            hb_ok = False

    if run_ok and hb_ok and episode.exit_code in (0,):
        episode.classification = "expected"
        reasons.append("max-time compatível, exit 0, recuperação dentro da janela")
    elif episode.exit_code == 0 and not run_ok:
        episode.classification = "unknown"
        reasons.append("exit 0 mas duração não compatível com max-time")
    else:
        episode.classification = "unknown"
        if not hb_ok:
            reasons.append("lacuna de heartbeat após reinício")
        if not reasons:
            reasons.append("evidências insuficientes")

    episode.reasons.extend(reasons)


def analyze_health_samples(
    rows: Iterable[dict[str, Any]],
    *,
    queue_expected_windows: list[tuple[float, float]],
    max_recovery_sec: int,
) -> tuple[int, int]:
    """Retorna (transient_health_events, persistent_health_failures)."""
    transient = 0
    persistent = 0

    def in_queue_window(ts: float) -> bool:
        for a, b in queue_expected_windows:
            if a <= ts <= b:
                return True
        return False

    for row in rows:
        ts = _parse_ts_iso(str(row.get("ts", "")))
        services = row.get("services") or {}
        for svc, state in services.items():
            st = normalize_health_label(str(state))
            if st == "healthy":
                continue
            if svc == "queue" and st in ("starting", "unhealthy", "restarting") and in_queue_window(ts):
                transient += 1
                continue
            if st in ("unhealthy", "exited", "missing", "unknown"):
                persistent += 1
            elif st in ("starting", "restarting") and svc != "queue":
                persistent += 1
    return transient, persistent


def analyze_stability(
    *,
    events: list[dict[str, Any]],
    queue_container_ids: list[str],
    queue_started_at: dict[str, float],
    queue_inspect: dict[str, Any],
    health_rows: list[dict[str, Any]],
    heartbeat_samples: list[dict[str, Any]],
    oom_delta: int,
    max_recovery_sec: int = 120,
    restart_delta_queue: int = 0,
) -> AnalysisResult:
    res = AnalysisResult()
    cfg = QueueWorkerConfig.from_inspect(queue_inspect)
    ids = {x for x in queue_container_ids if x}

    dies: list[tuple[float, dict[str, Any]]] = []
    starts: list[tuple[float, dict[str, Any]]] = []

    for ev in events:
        if not _match_container(ev, ids):
            continue
        ts = _event_epoch(ev)
        if container_die_event(ev):
            dies.append((ts, ev))
        action = (ev.get("Action") or "").lower()
        if action == "start" and (ev.get("Type") or "").lower() == "container":
            starts.append((ts, ev))

    if restart_delta_queue > 0 and not dies:
        res.unknown_restarts += restart_delta_queue
        res.evidence_complete = False
        res.notes.append("restart_count aumentou sem evento die capturado")

    dies.sort(key=lambda x: x[0])
    starts.sort(key=lambda x: x[0])

    episodes: list[RestartEpisode] = []
    for die_ts, die_ev in dies:
        cid = (die_ev.get("id") or "")[:64]
        exit_code = _die_exit_code(die_ev)
        start_ts = None
        for st_ts, _ in starts:
            if st_ts >= die_ts:
                start_ts = st_ts
                break
        run_before = None
        for key, started in queue_started_at.items():
            if not key:
                continue
            try:
                t0 = float(started)
            except (TypeError, ValueError):
                continue
            if die_ts > t0:
                run_before = die_ts - t0
                break

        ep = RestartEpisode(
            container_id=cid,
            die_ts=die_ts,
            start_ts=start_ts,
            exit_code=exit_code,
            oom_killed=False,
            run_seconds_before=run_before,
            classification="unknown",
        )
        episodes.append(ep)

    # heartbeat gap around restarts
    hb_gaps: list[float] = []
    sample_rows = []
    for h in heartbeat_samples:
        sample_ts = _parse_ts_iso(str(h.get("ts", "")))
        raw_ts = h.get("queue_ts")
        if raw_ts in (None, "", "NA"):
            sample_rows.append((sample_ts, None))
        else:
            try:
                sample_rows.append((sample_ts, float(int(str(raw_ts)))))
            except (TypeError, ValueError):
                sample_rows.append((sample_ts, None))
    sample_rows.sort(key=lambda x: x[0])
    valid_hb_rows = [r for r in sample_rows if r[1] is not None]
    heartbeat_collection_reliable = len(valid_hb_rows) >= 2
    if episodes and sample_rows and not valid_hb_rows:
        res.evidence_complete = False
        res.notes.append("nenhum heartbeat Redis válido na coleta")
    for ep in episodes:
        if ep.die_ts <= 0:
            continue
        before = [r for r in sample_rows if r[0] < ep.die_ts and r[1] is not None]
        after_valid = [r for r in sample_rows if ep.start_ts and r[0] > ep.start_ts and r[1] is not None]
        after_any = [r for r in sample_rows if ep.start_ts and r[0] > ep.start_ts]
        if before and after_valid:
            redis_gap = after_valid[0][1] - before[-1][1]
            sample_gap = after_valid[0][0] - before[-1][0]
            hb_gaps.append(min(redis_gap, sample_gap) if redis_gap >= 0 else sample_gap)
        elif before and after_any and heartbeat_collection_reliable:
            wall_gap = after_any[0][0] - before[-1][0]
            hb_gaps.append(wall_gap)
            res.notes.append(
                "heartbeat pós-reinício sem timestamp Redis; usado intervalo entre amostras"
            )
        elif before and after_any and not heartbeat_collection_reliable:
            res.evidence_complete = False
            res.notes.append(
                "heartbeat indisponível na coleta — gap não confundido com indisponibilidade do queue"
            )

    if hb_gaps:
        res.queue_heartbeat_gap_seconds = max(hb_gaps)

    expected_windows: list[tuple[float, float]] = []
    for ep in episodes:
        kernel_oom = False
        classify_queue_restart(
            ep,
            cfg,
            max_recovery_sec=max_recovery_sec,
            oom_delta=oom_delta,
            kernel_oom_at_die=kernel_oom,
            heartbeat_gap_sec=res.queue_heartbeat_gap_seconds,
        )
        if ep.classification == "expected":
            res.expected_recycles += 1
            end = (ep.start_ts or ep.die_ts) + max_recovery_sec
            expected_windows.append((ep.die_ts, end))
            if ep.start_ts and ep.die_ts:
                rec = ep.start_ts - ep.die_ts
                if res.queue_recovery_seconds is None or rec > res.queue_recovery_seconds:
                    res.queue_recovery_seconds = rec
        elif ep.classification == "unexpected":
            res.unexpected_restarts += 1
        else:
            res.unknown_restarts += 1

    # restarts sem die correspondente
    extra = restart_delta_queue - len(episodes)
    if extra > 0:
        res.unknown_restarts += extra
        res.evidence_complete = False

    res.episodes = episodes
    t, p = analyze_health_samples(health_rows, queue_expected_windows=expected_windows, max_recovery_sec=max_recovery_sec)
    res.transient_health_events = t
    res.persistent_health_failures = p

    if restart_delta_queue == 0 and not episodes:
        res.queue_recycle_observed = False
        res.queue_recycle_status = "not_observed"
        res.notes.append("reciclagem programada do queue não observada na janela do teste")
    elif res.expected_recycles > 0:
        res.queue_recycle_observed = True
        res.queue_recycle_status = "observed_expected"
    elif res.unexpected_restarts > 0:
        res.queue_recycle_observed = True
        res.queue_recycle_status = "observed_unexpected"
    elif res.unknown_restarts > 0 or episodes:
        res.queue_recycle_observed = True
        res.queue_recycle_status = "observed_unknown"
    else:
        res.queue_recycle_observed = False
        res.queue_recycle_status = "not_observed"

    return res


def merge_verdict_flags(result: AnalysisResult) -> dict[str, Any]:
    return {
        "expected_recycles": result.expected_recycles,
        "unexpected_restarts": result.unexpected_restarts,
        "unknown_restarts": result.unknown_restarts,
        "queue_recovery_seconds": result.queue_recovery_seconds,
        "queue_heartbeat_gap_seconds": result.queue_heartbeat_gap_seconds,
        "transient_health_events": result.transient_health_events,
        "persistent_health_failures": result.persistent_health_failures,
        "event_collection_errors": result.event_collection_errors,
        "evidence_complete": result.evidence_complete,
        "queue_recycle_observed": result.queue_recycle_observed,
        "queue_recycle_status": result.queue_recycle_status,
        "notes": result.notes,
        "episodes": [
            {
                "container_id": e.container_id,
                "die_ts": e.die_ts,
                "start_ts": e.start_ts,
                "exit_code": e.exit_code,
                "classification": e.classification,
                "run_seconds_before": e.run_seconds_before,
                "reasons": e.reasons,
            }
            for e in result.episodes
        ],
    }


def cli_analyze(path: str) -> int:
    """Lê JSON de entrada (stdin) com chaves events, queue_ids, inspect, health_rows, ..."""
    payload = json.load(sys.stdin)
    events = payload.get("events") or []
    result = analyze_stability(
        events=events,
        queue_container_ids=payload.get("queue_container_ids") or [],
        queue_started_at={k: float(v) for k, v in (payload.get("queue_started_at") or {}).items()},
        queue_inspect=payload.get("queue_inspect") or {},
        health_rows=payload.get("health_rows") or [],
        heartbeat_samples=payload.get("heartbeat_samples") or [],
        oom_delta=int(payload.get("oom_delta") or 0),
        max_recovery_sec=int(payload.get("max_recovery_sec") or 120),
        restart_delta_queue=int(payload.get("restart_delta_queue") or 0),
    )
    json.dump(merge_verdict_flags(result), sys.stdout, indent=2)
    return 0


if __name__ == "__main__":
    raise SystemExit(cli_analyze(""))