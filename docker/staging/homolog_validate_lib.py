#!/usr/bin/env python3
"""Helpers for validate-staging-homolog-build.sh (stdlib only; runs on CI host / VPS)."""
from __future__ import annotations

import argparse
import json
import re
import sys
from typing import Any

ECHO_ENTRY_KEY = "resources/js/echo.js"

# Endpoints públicos Reverb/Vite com loopback (não comentários genéricos de libs).
_LOOPBACK_WS_HOST = re.compile(
    r"""wsHost\s*:\s*["'](?:localhost|127\.0\.0\.1)["']""",
    re.IGNORECASE,
)
_LOOPBACK_BROADCASTER_HOST = re.compile(
    r"""(?:^|[^\w])host\s*:\s*["'](?:localhost|127\.0\.0\.1)["']""",
    re.IGNORECASE,
)
_PUBLIC_LOOPBACK_WS_URL = re.compile(
    r"""(?:wss?)://(?:127\.0\.0\.1|localhost)(?=[:"/]|["'])""",
    re.IGNORECASE,
)

_BROADCASTER_REVERB = re.compile(
    r"""broadcaster\s*:\s*["']reverb["']""",
    re.IGNORECASE,
)
_WS_HOST_IN_REGION = re.compile(
    r"""wsHost\s*:\s*["'](?P<host>[^"']+)["']""",
    re.IGNORECASE,
)
_WS_PORT = re.compile(
    r"""wsPort\s*:\s*(?:"(?P<dq>\d+)"|'(?P<sq>\d+)'|(?P<num>\d+))(?!\d)""",
    re.IGNORECASE,
)
_WSS_PORT = re.compile(
    r"""wssPort\s*:\s*(?:"(?P<dq>\d+)"|'(?P<sq>\d+)'|(?P<num>\d+))(?!\d)""",
    re.IGNORECASE,
)
_FORCE_TLS_ON = re.compile(r"""forceTLS\s*:\s*(?:!0|true)""", re.IGNORECASE)
_FORCE_TLS_OFF = re.compile(r"""forceTLS\s*:\s*(?:!1|false)""", re.IGNORECASE)

# Janela em torno de broadcaster:reverb + wsHost homolog (ignora defaults Pusher noutro trecho).
_REVERB_REGION_BEFORE = 500
_REVERB_REGION_AFTER = 500


def _port_digits(match: re.Match[str]) -> int:
    raw = match.group("dq") or match.group("sq") or match.group("num")
    if not raw:
        raise ValueError("port match sem dígitos")
    return int(raw)


def extract_effective_reverb_regions(content: str, *, ws_host: str) -> list[str]:
    """Trechos minificados com broadcaster Reverb e wsHost da aplicação."""
    host_needle = re.compile(
        rf"""wsHost\s*:\s*["']{re.escape(ws_host)}["']""",
        re.IGNORECASE,
    )
    regions: list[str] = []
    seen: set[tuple[int, int]] = set()
    for m in _BROADCASTER_REVERB.finditer(content):
        start = max(0, m.start() - _REVERB_REGION_BEFORE)
        end = min(len(content), m.end() + _REVERB_REGION_AFTER)
        region = content[start:end]
        if not host_needle.search(region):
            continue
        key = (start, end)
        if key not in seen:
            seen.add(key)
            regions.append(region)
    return regions


def reverb_region_ws_host(region: str) -> str | None:
    m = _WS_HOST_IN_REGION.search(region)
    return m.group("host") if m else None


def reverb_region_port_values(region: str, *, ws_host: str) -> tuple[set[int], set[int]]:
    """Portas após wsHost homolog no bloco (ignora wsPort:80 etc. antes do host)."""
    host_m = re.search(
        rf"""wsHost\s*:\s*["']{re.escape(ws_host)}["']""",
        region,
        re.IGNORECASE,
    )
    if not host_m:
        return set(), set()
    tail = region[host_m.start() :]
    ws_vals = {_port_digits(m) for m in _WS_PORT.finditer(tail)}
    wss_vals = {_port_digits(m) for m in _WSS_PORT.finditer(tail)}
    return ws_vals, wss_vals


def _exit(msg: str, code: int) -> None:
    print(msg, file=sys.stderr)
    raise SystemExit(code)


def load_vite_manifest(text: str) -> dict[str, Any]:
    try:
        data = json.loads(text)
    except json.JSONDecodeError as exc:
        _exit(f"manifest Vite: JSON inválido ({exc})", 5)
    if not isinstance(data, dict):
        _exit("manifest Vite: raiz deve ser objeto JSON", 5)
    return data


def validate_safe_build_asset_relpath(rel: str) -> None:
    if not rel or not isinstance(rel, str):
        _exit("manifest Vite: campo file vazio para echo", 4)
    if rel.startswith("/") or "\\" in rel or ".." in rel.split("/"):
        _exit(f"manifest Vite: caminho file inseguro: {rel!r}", 12)
    if not rel.startswith("assets/"):
        _exit(f"manifest Vite: file fora de public/build/assets: {rel!r}", 12)


def echo_asset_relpath_from_manifest(manifest: dict[str, Any]) -> str:
    entry = manifest.get(ECHO_ENTRY_KEY)
    if entry is None:
        _exit(f"manifest Vite: entrada ausente {ECHO_ENTRY_KEY!r}", 3)
    if not isinstance(entry, dict):
        _exit("manifest Vite: entrada echo.js deve ser objeto", 4)
    rel = entry.get("file")
    if not rel:
        _exit("manifest Vite: campo file ausente ou vazio para echo.js", 4)
    validate_safe_build_asset_relpath(rel)
    return rel


def iter_manifest_asset_relpaths(manifest: dict[str, Any]) -> list[str]:
    seen: set[str] = set()
    ordered: list[str] = []
    for value in manifest.values():
        if not isinstance(value, dict):
            continue
        rel = value.get("file")
        if not rel or not isinstance(rel, str):
            continue
        validate_safe_build_asset_relpath(rel)
        if rel not in seen:
            seen.add(rel)
            ordered.append(rel)
    return ordered


def validate_reverb_bundle(
    content: str,
    *,
    ws_host: str,
    ws_port: str,
    scheme: str,
    app_key: str | None,
) -> None:
    try:
        expect_port = int(ws_port)
    except ValueError:
        _exit(f"bundle echo: ws_port esperado inválido {ws_port!r}", 1)

    regions = extract_effective_reverb_regions(content, ws_host=ws_host)
    if not regions:
        if ws_host not in content:
            _exit(f"bundle echo: wsHost/host homolog ausente ({ws_host!r})", 10)
        _exit(
            "bundle echo: configuração Reverb efetiva ausente "
            "(broadcaster reverb + wsHost homolog no mesmo bloco)",
            10,
        )

    scheme_l = scheme.lower()
    if scheme_l not in ("https", "http"):
        _exit(f"bundle echo: scheme inválido {scheme!r}", 1)

    port_ok = False
    tls_ok = False
    wss_transport_ok = False
    host_ok = False
    key_ok = not bool(app_key)

    for region in regions:
        got_host = reverb_region_ws_host(region)
        if got_host != ws_host:
            continue
        host_ok = True

        ws_vals, wss_vals = reverb_region_port_values(region, ws_host=ws_host)
        if expect_port in ws_vals and expect_port in wss_vals:
            port_ok = True

        if scheme_l == "https":
            if _FORCE_TLS_ON.search(region) and "wss" in region:
                tls_ok = True
                wss_transport_ok = True
        elif not _FORCE_TLS_ON.search(region):
            tls_ok = True

        if app_key and app_key in region:
            key_ok = True

        if port_ok and tls_ok and (scheme_l != "https" or wss_transport_ok) and key_ok:
            return

    if not host_ok:
        _exit(f"bundle echo: wsHost incorreto no bloco Reverb (esperado {ws_host!r})", 10)
    if not port_ok:
        _exit(
            f"bundle echo: wsPort/wssPort={expect_port} ausentes no bloco Reverb efetivo",
            11,
        )
    if scheme_l == "https":
        if not tls_ok:
            _exit("bundle echo: scheme=https mas forceTLS não está ativo no Reverb", 13)
        if not wss_transport_ok:
            _exit("bundle echo: transporte wss ausente no Reverb (HTTPS)", 13)
    elif _FORCE_TLS_ON.search("".join(regions)):
        _exit("bundle echo: scheme=http mas forceTLS está ativo no Reverb", 13)

    if app_key and not key_ok:
        _exit("bundle echo: VITE_REVERB_APP_KEY (pública) ausente no bloco Reverb", 14)


def find_configured_loopback_issues(content: str, label: str) -> list[str]:
    issues: list[str] = []
    for pat, desc in (
        (_LOOPBACK_WS_HOST, "wsHost loopback"),
        (_LOOPBACK_BROADCASTER_HOST, "host loopback em config"),
        (_PUBLIC_LOOPBACK_WS_URL, "URL WebSocket loopback"),
    ):
        if pat.search(content):
            issues.append(f"{label}: {desc}")
    return issues


def cmd_echo_file() -> None:
    text = sys.stdin.read()
    manifest = load_vite_manifest(text)
    rel = echo_asset_relpath_from_manifest(manifest)
    sys.stdout.write(rel)


def cmd_list_assets() -> None:
    text = sys.stdin.read()
    manifest = load_vite_manifest(text)
    for rel in iter_manifest_asset_relpaths(manifest):
        print(rel)


def cmd_reverb_bundle(args: argparse.Namespace) -> None:
    content = sys.stdin.read()
    validate_reverb_bundle(
        content,
        ws_host=args.ws_host,
        ws_port=args.ws_port,
        scheme=args.scheme,
        app_key=args.app_key or None,
    )


def cmd_loopback_one(args: argparse.Namespace) -> None:
    body = sys.stdin.read()
    issues = find_configured_loopback_issues(body, args.label)
    if issues:
        for item in issues:
            print(item, file=sys.stderr)
        raise SystemExit(20)


def cmd_loopback_scan() -> None:
    """stdin: linhas 'path<TAB>conteúdo' sem quebras no conteúdo (legado)."""
    issues: list[str] = []
    for line in sys.stdin:
        line = line.rstrip("\n")
        if not line:
            continue
        path, _, body = line.partition("\t")
        if not path:
            continue
        issues.extend(find_configured_loopback_issues(body, path))
    if issues:
        for item in issues:
            print(item, file=sys.stderr)
        raise SystemExit(20)


def main() -> None:
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("echo-file", help="lê manifest Vite no stdin; imprime file relativo do echo")
    sub.add_parser("list-assets", help="lista todos os file= do manifest Vite")

    p_reverb = sub.add_parser("reverb-bundle", help="valida bundle echo no stdin")
    p_reverb.add_argument("--ws-host", required=True)
    p_reverb.add_argument("--ws-port", required=True)
    p_reverb.add_argument("--scheme", required=True)
    p_reverb.add_argument("--app-key", default="")

    sub.add_parser("loopback-scan", help="varre ficheiros JS (stdin tab-separated)")

    p_one = sub.add_parser("loopback-one", help="um ficheiro JS no stdin")
    p_one.add_argument("--label", required=True)

    args = parser.parse_args()
    if args.cmd == "echo-file":
        cmd_echo_file()
    elif args.cmd == "list-assets":
        cmd_list_assets()
    elif args.cmd == "reverb-bundle":
        cmd_reverb_bundle(args)
    elif args.cmd == "loopback-scan":
        cmd_loopback_scan()
    elif args.cmd == "loopback-one":
        cmd_loopback_one(args)


if __name__ == "__main__":
    main()