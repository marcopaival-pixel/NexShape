#!/usr/bin/env python3
"""Valida o template dinâmico Traefik do staging (stdlib apenas, sem credenciais)."""
from __future__ import annotations

import re
import sys
from pathlib import Path

ALLOWED_HOST = "homolog-nexshape.paivatech.com.br"
USERS_FILE = "/traefik/auth/nexshape-staging.htpasswd"
WEB_SVC = "http://nexshape-staging-web:80"
REVERB_SVC = "http://nexshape-staging-reverb:8080"

FORBIDDEN_PATTERNS = (
    re.compile(r"users:\s*\[", re.I),
    re.compile(r"\$apr1\$"),
    re.compile(r"\$2[aby]\$\d+\$"),
    re.compile(r"password\s*:", re.I),
    re.compile(r"127\.0\.0\.1"),
    re.compile(r"0\.0\.0\.0"),
)


def _fail(msg: str) -> None:
    print(f"FATAL: {msg}", file=sys.stderr)
    sys.exit(1)


def main() -> None:
    if len(sys.argv) != 2:
        _fail("uso: validate-traefik-dynamic.py <nexshape-staging.yaml.template>")
    path = Path(sys.argv[1])
    text = path.read_text(encoding="utf-8")

    for pat in FORBIDDEN_PATTERNS:
        if pat.search(text):
            _fail(f"conteúdo proibido no template ({pat.pattern})")

    if ALLOWED_HOST not in text:
        _fail(f"Host {ALLOWED_HOST} ausente do template")
    if text.count(f"Host(`{ALLOWED_HOST}`)") < 3:
        _fail("esperado Host em routers HTTP, HTTPS e Reverb")
    if "PathPrefix(`/apps`)" in text:
        _fail("/apps não deve ser exposto no template público")
    if "PathPrefix(`/app/`)" not in text or "Path(`/app`)" not in text:
        _fail("rota Reverb deve usar PathPrefix(`/app/`) e Path(`/app`)")

    if USERS_FILE not in text or "removeHeader: true" not in text:
        _fail("basicAuth usersFile/removeHeader ausentes ou incorretos")

    if WEB_SVC not in text or REVERB_SVC not in text:
        _fail("URLs de serviço internos incorretas")

    if "certResolver: letsencrypt" not in text:
        _fail("TLS letsencrypt ausente nos routers HTTPS")

    for router in ("nexshape-staging-https", "nexshape-staging-reverb-wss"):
        block = _router_block(text, router)
        if "entryPoints:" not in block or "https" not in block:
            _fail(f"router {router} sem entryPoint https")
        if "nexshape-staging-basicauth" not in block and "nexshape-staging-https-chain" not in block:
            if router == "nexshape-staging-reverb-wss" and "nexshape-staging-reverb-chain" not in block:
                _fail(f"router {router} sem cadeia com basicauth")
            if router == "nexshape-staging-https" and "nexshape-staging-https-chain" not in block:
                _fail(f"router {router} sem cadeia com basicauth")

    if "nexshape-staging-http:" in text:
        http_block = _router_block(text, "nexshape-staging-http")
        if "nexshape-staging-http-to-https" not in http_block:
            _fail("router HTTP sem redirect para HTTPS")

    print("OK: traefik dynamic template")


def _router_block(text: str, name: str) -> str:
    marker = f"    {name}:"
    start = text.find(marker)
    if start < 0:
        _fail(f"router {name} não encontrado")
    rest = text[start + len(marker) :]
    # Próximo router no mesmo nível de indentação (4 espaços + nome).
    nxt = re.search(r"\n    nexshape-staging-", rest)
    if nxt:
        rest = rest[: nxt.start()]
    return rest


if __name__ == "__main__":
    main()