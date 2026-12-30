#!/usr/bin/env python3
"""Valida TRUSTED_PROXIES (sem wildcard) para homolog HTTPS."""
from __future__ import annotations

import ipaddress
import re
import sys

FORBIDDEN = frozenset({"*", "**", "0.0.0.0/0", "::/0", "any"})
PRIVATE_OK = True  # redes Docker RFC1918 permitidas quando explícitas


def _fail(msg: str) -> None:
    print(f"FATAL: {msg}", file=sys.stderr)
    sys.exit(1)


def _parse_entry(raw: str) -> ipaddress.IPv4Network | ipaddress.IPv6Network | ipaddress.IPv4Address | ipaddress.IPv6Address:
    raw = raw.strip()
    if not raw:
        _fail("entrada vazia em TRUSTED_PROXIES")
    if raw in FORBIDDEN or "*" in raw:
        _fail(f"wildcard não permitido em TRUSTED_PROXIES: {raw!r}")
    try:
        if "/" in raw:
            return ipaddress.ip_network(raw, strict=False)
        return ipaddress.ip_address(raw)
    except ValueError as exc:
        _fail(f"TRUSTED_PROXIES inválido {raw!r}: {exc}")


def validate_trusted_proxies(value: str, *, ingress_mode: bool = False) -> list[str]:
    if not value or not value.strip():
        if ingress_mode:
            _fail("TRUSTED_PROXIES obrigatório quando NEXSHAPE_STAGING_INGRESS=1")
        return []

    entries = [e.strip() for e in value.split(",") if e.strip()]
    if not entries:
        if ingress_mode:
            _fail("TRUSTED_PROXIES vazio com ingress ativo")
        return []

    parsed: list[str] = []
    for entry in entries:
        if re.search(r"\s", entry):
            _fail(f"espaços não permitidos no entry: {entry!r}")
        net = _parse_entry(entry)
        parsed.append(entry)
        # Desencorajar confiança global
        if isinstance(net, (ipaddress.IPv4Network, ipaddress.IPv6Network)):
            min_prefix = 20 if net.version == 4 else 64
            if net.prefixlen < min_prefix:
                _fail(
                    f"CIDR muito amplo ({net}) — use /{min_prefix}+ ou IP único do Traefik"
                )
    return parsed


def main() -> None:
    if len(sys.argv) < 2:
        _fail("uso: validate-trusted-proxies.py <valor> [--ingress-required]")
    value = sys.argv[1]
    ingress = "--ingress-required" in sys.argv[2:]
    validate_trusted_proxies(value, ingress_mode=ingress)
    print("OK: TRUSTED_PROXIES")


if __name__ == "__main__":
    main()