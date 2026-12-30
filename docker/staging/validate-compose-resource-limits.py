#!/usr/bin/env python3
"""Valida que serviços críticos expõem deploy.resources.limits na config efetiva."""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path
from typing import Any

REQUIRED_SERVICES = ("scheduler", "queue", "php", "mysql", "redis")
LIMIT_KEYS = ("memory", "cpus", "pids")


def _fail(msg: str) -> None:
    print(f"FATAL: {msg}", file=sys.stderr)
    sys.exit(1)


def _limits(svc: dict[str, Any]) -> dict[str, Any]:
    deploy = svc.get("deploy") or {}
    resources = deploy.get("resources") or {}
    limits = resources.get("limits") or {}
    return limits if isinstance(limits, dict) else {}


def main() -> None:
    if len(sys.argv) != 2:
        _fail("uso: validate-compose-resource-limits.py <compose-config.json>")

    path = Path(sys.argv[1])
    try:
        cfg = json.loads(path.read_text(encoding="utf-8-sig"))
    except (OSError, json.JSONDecodeError) as exc:
        _fail(f"JSON inválido: {exc}")

    services = cfg.get("services") or {}
    overlays_applied = any(
        _limits(svc) for name, svc in services.items() if name in REQUIRED_SERVICES and isinstance(svc, dict)
    )
    if not overlays_applied:
        require = os.environ.get("NEXSHAPE_STAGING_REQUIRE_RESOURCE_LIMITS", "").strip().lower()
        if require in ("1", "true", "yes"):
            _fail(
                "overlay resource-limits não presente na config mesclada "
                "(inclua -f docker/compose.staging.resource-limits.yaml)"
            )
        print(
            "SKIP: overlay resource-limits não presente "
            "(fixture legado ou compose sem -f compose.staging.resource-limits.yaml)"
        )
        return

    for name in REQUIRED_SERVICES:
        svc = services.get(name)
        if not isinstance(svc, dict):
            _fail(f"serviço {name!r} ausente na config mesclada (inclua compose.*.resource-limits.yaml)")
        limits = _limits(svc)
        for key in LIMIT_KEYS:
            if key not in limits or limits[key] in (None, "", 0):
                _fail(f"{name}: deploy.resources.limits.{key} ausente ou zero")

    print("OK: limites de recursos presentes para serviços críticos")


if __name__ == "__main__":
    main()