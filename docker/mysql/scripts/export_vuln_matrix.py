#!/usr/bin/env python3
"""Gera tabela resumida a partir do export JSON do scanner Coolify."""
from __future__ import annotations

import json
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SRC = ROOT / "docs/nex-shapemain-eteqmce5vtxizh13kg21blwc-vulnerabilities-2026-12-29.json"
OUT = ROOT / "docs/security/_matrix_generated.md"

SEV_ORDER = ("Critical", "High", "Medium", "Low")


def main() -> None:
    data = json.loads(SRC.read_text(encoding="utf-8"))
    findings = data["findings"]
    by_id: dict[str, dict] = {}
    for row in findings:
        rid = row["id"]
        if rid not in by_id:
            by_id[rid] = {**row, "export_rows": 0}
        by_id[rid]["export_rows"] += 1

    lines = [
        "# Matriz gerada (fonte: export Coolify 2026-12-29)",
        "",
        f"- Ocorrências no export: **{len(findings)}**",
        f"- Identificadores únicos: **{len(by_id)}**",
        f"- Severidades: {dict(Counter(f['severity'] for f in findings))}",
        f"- Tipos: {dict(Counter(f['package_type'] for f in findings))}",
        "",
        "| ID | Severidade | Pacote | Versão | Corrigido em | Linhas duplicadas no export |",
        "|---|---|---|---|---|---|",
    ]
    for rid in sorted(
        by_id,
        key=lambda k: (SEV_ORDER.index(by_id[k]["severity"]), k),
    ):
        f = by_id[rid]
        lines.append(
            f"| {f['id']} | {f['severity']} | `{f['package']}` ({f['package_type']}) "
            f"| {f['version']} | {f.get('fixed_in', '')} | {f['export_rows']} |"
        )
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"Wrote {OUT}")


if __name__ == "__main__":
    main()