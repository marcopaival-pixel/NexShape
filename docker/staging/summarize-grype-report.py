#!/usr/bin/env python3
"""Resume grype.json (VPS) — uso local após copiar scans-pr30."""
from __future__ import annotations

import json
import sys
from collections import Counter
from pathlib import Path


def main() -> None:
    if len(sys.argv) != 2:
        print("uso: summarize-grype-report.py <grype.json>", file=sys.stderr)
        sys.exit(1)
    data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    matches = data.get("matches") or []
    sev = Counter()
    for m in matches:
        vuln = m.get("vulnerability") or {}
        s = (vuln.get("severity") or "unknown").upper()
        sev[s] += 1
    print(f"matches={len(matches)}")
    for k in ("CRITICAL", "HIGH", "MEDIUM", "LOW", "NEGLIGIBLE", "UNKNOWN"):
        if sev.get(k):
            print(f"{k}={sev[k]}")


if __name__ == "__main__":
    main()