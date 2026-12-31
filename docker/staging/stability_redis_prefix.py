#!/usr/bin/env python3
"""Resolve prefixo Redis Laravel (REDIS_PREFIX ou slug APP_NAME + _database_)."""
from __future__ import annotations

import os
import re
import sys


def slug(title: str, separator: str = "-") -> str:
    title = title.lower()
    title = re.sub(r"[^a-z0-9" + re.escape(separator) + r"\s-]+", "", title)
    title = re.sub(r"[" + re.escape(separator) + r"\s-]+", separator, title)
    return title.strip(separator)


def prefix_from_env_file(env_file: str) -> str:
    prefix = ""
    app_name = "laravel"
    if env_file and os.path.isfile(env_file):
        with open(env_file, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                if line.startswith("REDIS_PREFIX="):
                    val = line.split("=", 1)[1].strip().strip('"').strip("'")
                    if val:
                        prefix = val
                elif line.startswith("APP_NAME="):
                    val = line.split("=", 1)[1].strip().strip('"').strip("'")
                    if val:
                        app_name = val
    if not prefix:
        prefix = slug(app_name, "_") + "_database_"
    return prefix


def main() -> int:
    print(prefix_from_env_file(sys.argv[1] if len(sys.argv) > 1 else ""))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())