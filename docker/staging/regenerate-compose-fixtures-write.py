#!/usr/bin/env python3
"""Escreve fixtures a partir de docker/staging/fixtures/.gen-tmp/*.json."""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path


def main() -> None:
    gen = Path(os.environ.get("GEN", ""))
    if not gen.is_dir():
        print("FATAL: GEN não definido ou inválido", file=sys.stderr)
        sys.exit(1)
    fixtures = gen.parent

    def write(src_name: str, dst_name: str) -> None:
        data = json.loads((gen / src_name).read_text(encoding="utf-8-sig"))
        (fixtures / dst_name).write_text(
            json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
        )

    write("compose-ssh.json", "compose-effective-valid.json")
    write("compose-ingress.json", "compose-effective-ingress.json")

    data = json.loads((fixtures / "compose-effective-valid.json").read_text(encoding="utf-8"))
    for svc in data.get("services", {}).values():
        if isinstance(svc, dict):
            svc.pop("deploy", None)
    (fixtures / "compose-effective-missing-resource-limits.json").write_text(
        json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )


if __name__ == "__main__":
    main()