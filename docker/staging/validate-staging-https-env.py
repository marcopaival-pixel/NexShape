#!/usr/bin/env python3
"""Valida variáveis .env.staging obrigatórias com NEXSHAPE_STAGING_INGRESS=1."""
from __future__ import annotations

import re
import sys
from pathlib import Path

HOMOLOG_HOST = "homolog-nexshape.paivatech.com.br"
HTTPS_APP_URL = f"https://{HOMOLOG_HOST}"


def _fail(msg: str) -> None:
    print(f"FATAL: {msg}", file=sys.stderr)
    sys.exit(1)


def _parse_env(path: Path) -> dict[str, str]:
    data: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if "=" not in line:
            continue
        key, _, val = line.partition("=")
        data[key.strip()] = val.strip().strip('"').strip("'")
    return data


def validate_https_env(env: dict[str, str]) -> None:
    app_url = env.get("APP_URL", "")
    if app_url.rstrip("/") != HTTPS_APP_URL:
        _fail(f"APP_URL deve ser {HTTPS_APP_URL} com ingress (got: {app_url!r})")

    pub = env.get("APP_PUBLIC_URL", app_url).rstrip("/")
    if pub != HTTPS_APP_URL:
        _fail(f"APP_PUBLIC_URL deve ser {HTTPS_APP_URL} (got: {pub!r})")

    secure = env.get("SESSION_SECURE_COOKIE", "").lower()
    if secure not in ("true", "1", "yes", "on"):
        _fail("SESSION_SECURE_COOKIE deve ser true com ingress HTTPS")

    domain = env.get("SESSION_DOMAIN", "")
    if domain not in (HOMOLOG_HOST, f".{HOMOLOG_HOST.split('.', 1)[-1]}"):
        _fail(
            f"SESSION_DOMAIN deve ser {HOMOLOG_HOST} ou domínio pai controlado "
            f"(got: {domain!r})"
        )

    sanctum = env.get("SANCTUM_STATEFUL_DOMAINS", "")
    domains = {d.strip() for d in sanctum.split(",") if d.strip()}
    if HOMOLOG_HOST not in domains:
        _fail(
            f"SANCTUM_STATEFUL_DOMAINS deve incluir {HOMOLOG_HOST} "
            f"(got: {sanctum!r})"
        )

    tp = env.get("TRUSTED_PROXIES", "")
    if not tp or tp.strip() in ("*", "0.0.0.0/0", "::/0"):
        _fail("TRUSTED_PROXIES obrigatório e sem wildcard com ingress")

    reverb_origin = env.get("REVERB_ALLOWED_ORIGINS", "")
    if reverb_origin and HOMOLOG_HOST not in reverb_origin:
        _fail(
            f"REVERB_ALLOWED_ORIGINS deve incluir {HOMOLOG_HOST} quando definido "
            f"(got: {reverb_origin!r})"
        )

    scheme = env.get("REVERB_SCHEME", env.get("REVERB_CLIENT_SCHEME", "")).lower()
    if scheme and scheme != "https":
        _fail(f"REVERB_SCHEME/REVERB_CLIENT_SCHEME deve ser https (got: {scheme!r})")

    if re.search(r"^http://127\.0\.0\.1", app_url):
        _fail("APP_URL ainda aponta para túnel local com ingress activo")


def main() -> None:
    if len(sys.argv) != 2:
        _fail("uso: validate-staging-https-env.py <docker/.env.staging>")
    path = Path(sys.argv[1])
    if not path.is_file():
        _fail(f"ficheiro ausente: {path}")
    validate_https_env(_parse_env(path))
    print("OK: env staging HTTPS")


if __name__ == "__main__":
    main()