#!/usr/bin/env python3
"""Validação estrutural da config efetiva do Compose staging 1 (JSON de docker compose config)."""
from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any

STAGING_PROJECT = "nexshape-staging-1"
STAGING_NETWORK = "nexshape-staging-1-net"
STAGING_INGRESS_NETWORK = "nexshape-staging-1-ingress"
STAGING_INGRESS_COMPOSE_KEY = "nexshape-staging-ingress"
INGRESS_SERVICES = frozenset({"web", "reverb"})
INGRESS_DNS_ALIASES = {
    "web": frozenset({"nexshape-staging-web"}),
    "reverb": frozenset({"nexshape-staging-reverb"}),
}
BACKEND_ONLY_SERVICES = frozenset({"mysql", "redis", "php", "queue", "scheduler"})
STAGING_VOLUMES = frozenset(
    {
        "nexshape-staging-1-mysql",
        "nexshape-staging-1-redis",
        "nexshape-staging-1-storage",
        "nexshape-staging-1-bootstrap-cache",
    }
)
# Tags explícitas — sem wildcards.
# alpine-79e1914 = merge PR #20 na main (79e191493… — CI verde, rotação logs, FastCGI runtime); build VPS com este SHA.
# alpine-157c55d = follow-up parcial exit 78 (sem commits f85b459..352fda2 — preferir alpine-79e1914).
# alpine-64390bf = correção inicial exit 78 (CI falhava — não usar em VPS sem 157c55d+).
# alpine-d88f7bb = release anterior (reproduz exit 78 — rollback apenas emergência).
# alpine-4b72297 = release seeders/catálogo/Finance Hub (commit de código 4b722974…).
# alpine-0bfc4c0 = fix scheduler/pulse OOM (PR #26 — build imutável pós-merge).
# alpine-fc9d812 = commit fc9d8122c164809c917643e04b6d0360e6171427 (#28 staging-guards CI — build imutável VPS).
# alpine-90b43eb / alpine-e0cadb9 / alpine-poc = rollback staging (reverter NEXSHAPE_PHP_IMAGE no .env).
# web:4b72297 = Nginx/assets alinhados ao mesmo CODE_SHA (VPS, homologação atual).
# web:7218ea4 = rollback allowlist; imagem não disponível na VPS desde rebuild web 4b72297.
ALLOWED_IMAGES = frozenset(
    {
        "nexshape-production-php:alpine-0bfc4c0",
        "nexshape-production-php:alpine-fc9d812",
        "nexshape-production-php:alpine-79e1914",
        "nexshape-production-php:alpine-157c55d",
        "nexshape-production-php:alpine-64390bf",
        "nexshape-production-php:alpine-d88f7bb",
        "nexshape-production-php:alpine-4b72297",
        "nexshape-production-php:alpine-staging-https-1",
        "nexshape-production-php:alpine-90b43eb",
        "nexshape-production-php:alpine-e0cadb9",
        "nexshape-production-php:alpine-poc",
        "nexshape-production-web:4b72297",
        "nexshape-production-web:7218ea4",
        # Homolog HTTPS (build manual VPS — ver docker/staging/build-staging-homolog-images.sh)
        "nexshape-production-web:0bfc4c0",
        "nexshape-production-web:fc9d812",
        "nexshape-production-web:staging-https-1",
        "nexshape-production-mysql:c197221",
        "nexshape-production-redis:c197221",
    }
)
FORBIDDEN_IMAGE_SUFFIXES = (":latest",)
FORBIDDEN_IMAGE_SUBSTRINGS = ("*",)
PHP_ENV_SERVICES = frozenset({"php", "queue", "scheduler", "reverb"})
FORBIDDEN_SUBSTRINGS = (
    "projetoacademia",
    "/var/run/docker.sock",
    "compose.production",
)
PROD_VOLUME_PREFIXES = (
    "nexshape-production-",
    "nexshape_prod",
)


def _fail(msg: str) -> None:
    print(f"FATAL: {msg}", file=sys.stderr)
    sys.exit(1)


def _env(svc: dict[str, Any], key: str) -> str | None:
    env = svc.get("environment") or {}
    if not isinstance(env, dict):
        return None
    val = env.get(key)
    if val is None:
        return None
    return str(val)


def _check_project(cfg: dict[str, Any]) -> None:
    if cfg.get("name") != STAGING_PROJECT:
        _fail(f"projeto Compose deve ser {STAGING_PROJECT} (got: {cfg.get('name')!r})")


def _ingress_enabled(cfg: dict[str, Any]) -> bool:
    networks = cfg.get("networks") or {}
    for _key, net in networks.items():
        if isinstance(net, dict) and (net.get("name") or _key) == STAGING_INGRESS_NETWORK:
            return True
    return False


def _service_network_aliases(svc: dict[str, Any], net_key: str) -> set[str]:
    nets = svc.get("networks") or {}
    entry = nets.get(net_key)
    if entry is None:
        return set()
    if entry is None or entry is True:
        return set()
    if isinstance(entry, dict):
        aliases = entry.get("aliases") or []
        return {str(a) for a in aliases}
    return set()


def _check_networks(cfg: dict[str, Any]) -> None:
    networks = cfg.get("networks") or {}
    if not networks:
        _fail("nenhuma rede definida na config efetiva")
    names = set()
    ingress = _ingress_enabled(cfg)
    for key, net in networks.items():
        if not isinstance(net, dict):
            _fail("entrada de rede inválida")
        name = net.get("name") or key
        names.add(name)
        if name == STAGING_NETWORK:
            if net.get("internal") is not True:
                _fail(
                    f"rede {STAGING_NETWORK} deve ter internal=true "
                    "(override docker/compose.staging.network-internal.yaml)"
                )
            if net.get("external"):
                _fail(f"rede {STAGING_NETWORK} não pode ser external")
            continue
        if name == STAGING_INGRESS_NETWORK:
            if not ingress:
                _fail("rede de ingresso definida sem topologia ingress esperada")
            if net.get("external") is not True:
                _fail(
                    f"rede {STAGING_INGRESS_NETWORK} deve ser external=true "
                    "(criada na VPS com docker network create)"
                )
            continue
        _fail(f"rede não autorizada: {name}")

    expected = {STAGING_NETWORK, STAGING_INGRESS_NETWORK} if ingress else {STAGING_NETWORK}
    if names != expected:
        _fail(f"redes esperadas {sorted(expected)} (got: {sorted(names)})")


def _check_volumes_top(cfg: dict[str, Any]) -> None:
    volumes = cfg.get("volumes") or {}
    if not volumes:
        _fail("volumes staging ausentes na config efetiva")
    rendered = set()
    for _key, vol in volumes.items():
        if not isinstance(vol, dict):
            _fail("entrada de volume inválida")
        name = vol.get("name")
        if not name:
            _fail(f"volume {_key!r} sem nome fixo de staging")
        rendered.add(name)
    if rendered != STAGING_VOLUMES:
        missing = STAGING_VOLUMES - rendered
        extra = rendered - STAGING_VOLUMES
        if missing:
            _fail(f"volumes staging em falta: {sorted(missing)}")
        if extra:
            _fail(f"volumes não autorizados: {sorted(extra)}")


def _assert_image_allowed(svc_name: str, image: str) -> None:
    for sub in FORBIDDEN_IMAGE_SUBSTRINGS:
        if sub in image:
            _fail(f"imagem com curinga não permitida em {svc_name!r}: {image}")
    for suffix in FORBIDDEN_IMAGE_SUFFIXES:
        if image.endswith(suffix) or image == suffix.lstrip(":"):
            _fail(f"tag :latest não permitida em {svc_name!r}: {image}")
    if image not in ALLOWED_IMAGES:
        _fail(f"imagem não autorizada em {svc_name!r}: {image}")


def _check_services(cfg: dict[str, Any]) -> None:
    services = cfg.get("services") or {}
    if not services:
        _fail("nenhum serviço na config efetiva")

    for svc_name, svc in services.items():
        if not isinstance(svc, dict):
            _fail(f"serviço {svc_name!r} inválido")

        image = svc.get("image")
        if not image:
            _fail(f"serviço {svc_name!r} sem image")
        _assert_image_allowed(svc_name, image)

        ingress = _ingress_enabled(cfg)
        net_keys = set((svc.get("networks") or {}).keys())
        if ingress:
            if svc_name in INGRESS_SERVICES:
                if net_keys != {"nexshape-staging", STAGING_INGRESS_COMPOSE_KEY}:
                    _fail(
                        f"serviço {svc_name!r} deve usar nexshape-staging + "
                        f"{STAGING_INGRESS_COMPOSE_KEY} (got: {sorted(net_keys)})"
                    )
                aliases = _service_network_aliases(svc, STAGING_INGRESS_COMPOSE_KEY)
                if aliases != INGRESS_DNS_ALIASES[svc_name]:
                    _fail(
                        f"aliases DNS de ingresso em {svc_name!r} devem ser "
                        f"{sorted(INGRESS_DNS_ALIASES[svc_name])} (got: {sorted(aliases)})"
                    )
            elif svc_name in BACKEND_ONLY_SERVICES:
                if net_keys != {"nexshape-staging"}:
                    _fail(
                        f"serviço {svc_name!r} não pode entrar na rede de ingresso "
                        f"(got: {sorted(net_keys)})"
                    )
            else:
                _fail(f"serviço desconhecido na validação ingress: {svc_name!r}")
        else:
            if net_keys != {"nexshape-staging"}:
                _fail(f"serviço {svc_name!r} usa rede inesperada: {sorted(net_keys)}")

        for port in svc.get("ports") or []:
            if isinstance(port, dict):
                published = port.get("published")
                if published is not None:
                    host_ip = port.get("host_ip")
                    if host_ip != "127.0.0.1":
                        _fail(
                            f"porta publicada em {svc_name!r} deve usar 127.0.0.1 "
                            f"(got host_ip={host_ip!r}, published={published!r})"
                        )
            elif isinstance(port, str) and ":" in port:
                host = port.split(":")[0]
                if host not in ("127.0.0.1", ""):
                    _fail(f"porta publicada em {svc_name!r} deve usar 127.0.0.1 (got: {port})")

        for mount in svc.get("volumes") or []:
            if isinstance(mount, str):
                src = mount.split(":")[0]
                if src.startswith("/") or src.startswith(".") or "\\" in src:
                    _fail(f"bind mount não permitido em {svc_name!r}: {mount}")
                continue
            if not isinstance(mount, dict):
                continue
            mtype = mount.get("type", "volume")
            if mtype == "bind":
                src = mount.get("source", "")
                _fail(f"bind mount não permitido em {svc_name!r}: {src}")
            if mtype == "volume":
                vol_name = mount.get("volume", {}).get("name") if isinstance(mount.get("volume"), dict) else None
                source = mount.get("source", "")
                resolved = vol_name or source
                for prefix in PROD_VOLUME_PREFIXES:
                    if resolved.startswith(prefix):
                        _fail(f"volume de produção em {svc_name!r}: {resolved}")

        if svc_name == "mysql":
            db = _env(svc, "MYSQL_DATABASE")
            if db != "nexshape_staging":
                _fail(f"MYSQL_DATABASE deve ser nexshape_staging (got: {db!r})")

        if svc_name in PHP_ENV_SERVICES:
            if _env(svc, "APP_ENV") != "staging":
                _fail(f"APP_ENV=staging obrigatório em {svc_name!r}")
            if _env(svc, "DB_DATABASE") != "nexshape_staging":
                _fail(f"DB_DATABASE=nexshape_staging obrigatório em {svc_name!r}")
            if _env(svc, "DB_HOST") != "mysql":
                _fail(f"DB_HOST=mysql obrigatório em {svc_name!r}")
            if _env(svc, "REDIS_HOST") != "redis":
                _fail(f"REDIS_HOST=redis obrigatório em {svc_name!r}")


def _check_forbidden_literals(cfg: dict[str, Any]) -> None:
    blob = json.dumps(cfg, ensure_ascii=False)
    for needle in FORBIDDEN_SUBSTRINGS:
        if needle in blob:
            _fail(f"config efetiva referencia recurso proibido ({needle})")


def main() -> None:
    if len(sys.argv) != 2:
        _fail("uso: validate-compose-config.py <compose-config.json>")
    path = Path(sys.argv[1])
    try:
        cfg = json.loads(path.read_text(encoding="utf-8-sig"))
    except (OSError, json.JSONDecodeError) as exc:
        _fail(f"JSON inválido: {exc}")
    if not isinstance(cfg, dict):
        _fail("raiz JSON deve ser objeto")

    _check_project(cfg)
    _check_forbidden_literals(cfg)
    _check_networks(cfg)
    _check_volumes_top(cfg)
    _check_services(cfg)


if __name__ == "__main__":
    main()