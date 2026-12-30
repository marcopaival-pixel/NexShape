#!/usr/bin/env python3
"""Testes unitários do parser/validador homolog (stdlib unittest)."""
from __future__ import annotations

import json
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent
LIB = ROOT / "homolog_validate_lib.py"
MANIFEST_FIX = ROOT / "fixtures" / "homolog-validate-vite-manifests"

sys.path.insert(0, str(ROOT))
import homolog_validate_lib as hvl  # noqa: E402

HOST = "homolog-nexshape.paivatech.com.br"
KEY = "test_public_reverb_key"

ECHO_JS_NUMERIC = (
    'window.Echo=new function(){this.opts={broadcaster:"reverb",key:"test_public_reverb_key",'
    f'wsHost:"{HOST}",wsPort:443,wssPort:443,forceTLS:!0,'
    'enabledTransports:["ws","wss"]};};'
)

ECHO_JS_STRING_PORTS = (
    "var PusherDefaults={wsPort:80,wssPort:443,host:\"pusher.com\"};"
    'window.Echo=new Echo({broadcaster:"reverb",key:"test_public_reverb_key",'
    f'wsHost:"{HOST}",wsPort:"443",wssPort:"443",forceTLS:!0,'
    'enabledTransports:["ws","wss"]});'
)

ECHO_JS_SINGLE_QUOTES = (
    'window.Echo=new Echo({broadcaster:\'reverb\',key:\'k\','
    f"wsHost:'{HOST}',wsPort:'443',wssPort:'443',forceTLS:!0,"
    'enabledTransports:["ws","wss"]});'
)


def run_reverb_cli(bundle: str, *, port: str = "443", scheme: str = "https", key: str = KEY) -> int:
    proc = subprocess.run(
        [
            sys.executable,
            str(LIB),
            "reverb-bundle",
            "--ws-host",
            HOST,
            "--ws-port",
            port,
            "--scheme",
            scheme,
            "--app-key",
            key,
        ],
        input=bundle,
        text=True,
        capture_output=True,
        check=False,
    )
    return proc.returncode


class ManifestParseTests(unittest.TestCase):
    def test_multiline_dynamic_import_resolves_echo_file(self) -> None:
        text = (MANIFEST_FIX / "multiline-dynamic-import.json").read_text(encoding="utf-8")
        manifest = hvl.load_vite_manifest(text)
        self.assertEqual(
            hvl.echo_asset_relpath_from_manifest(manifest),
            "assets/echo-Dae7MIBr.js",
        )

    def test_minified_manifest(self) -> None:
        text = (MANIFEST_FIX / "minified-single-line.json").read_text(encoding="utf-8")
        manifest = hvl.load_vite_manifest(text)
        self.assertEqual(
            hvl.echo_asset_relpath_from_manifest(manifest),
            "assets/echo-Dae7MIBr.js",
        )

    def test_invalid_json_exits(self) -> None:
        text = (MANIFEST_FIX / "invalid-json.json").read_text(encoding="utf-8")
        with self.assertRaises(SystemExit) as ctx:
            hvl.load_vite_manifest(text)
        self.assertEqual(ctx.exception.code, 5)

    def test_missing_file_field(self) -> None:
        text = (MANIFEST_FIX / "missing-file-field.json").read_text(encoding="utf-8")
        manifest = hvl.load_vite_manifest(text)
        with self.assertRaises(SystemExit) as ctx:
            hvl.echo_asset_relpath_from_manifest(manifest)
        self.assertEqual(ctx.exception.code, 4)

    def test_path_traversal_rejected(self) -> None:
        manifest = {"resources/js/echo.js": {"file": "../escape.js"}}
        with self.assertRaises(SystemExit) as ctx:
            hvl.echo_asset_relpath_from_manifest(manifest)
        self.assertEqual(ctx.exception.code, 12)

    def test_cli_echo_file_stdin(self) -> None:
        payload = json.dumps(
            {
                "resources/js/echo.js": {
                    "file": "assets/echo-x.js",
                    "isDynamicEntry": True,
                }
            }
        )
        proc = subprocess.run(
            [sys.executable, str(LIB), "echo-file"],
            input=payload,
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(proc.returncode, 0)
        self.assertEqual(proc.stdout.strip(), "assets/echo-x.js")


class ReverbRegionTests(unittest.TestCase):
    def test_extract_region_requires_reverb_and_host(self) -> None:
        only_pusher = "function x(){return {wsPort:80,wssPort:443}}"
        self.assertEqual(hvl.extract_effective_reverb_regions(only_pusher, ws_host=HOST), [])
        regions = hvl.extract_effective_reverb_regions(ECHO_JS_STRING_PORTS, ws_host=HOST)
        self.assertEqual(len(regions), 1)
        ws, wss = hvl.reverb_region_port_values(regions[0], ws_host=HOST)
        self.assertEqual(ws, {443})
        self.assertEqual(wss, {443})
        self.assertNotIn(80, ws)


class ReverbBundleTests(unittest.TestCase):
    def test_valid_numeric_ports(self) -> None:
        hvl.validate_reverb_bundle(
            ECHO_JS_NUMERIC,
            ws_host=HOST,
            ws_port="443",
            scheme="https",
            app_key=KEY,
        )

    def test_valid_string_ports_with_pusher_defaults(self) -> None:
        hvl.validate_reverb_bundle(
            ECHO_JS_STRING_PORTS,
            ws_host=HOST,
            ws_port="443",
            scheme="https",
            app_key=KEY,
        )

    def test_valid_single_quoted_ports(self) -> None:
        hvl.validate_reverb_bundle(
            ECHO_JS_SINGLE_QUOTES,
            ws_host=HOST,
            ws_port="443",
            scheme="https",
            app_key="k",
        )

    def test_wrong_port_numeric(self) -> None:
        with self.assertRaises(SystemExit) as ctx:
            hvl.validate_reverb_bundle(
                ECHO_JS_NUMERIC,
                ws_host=HOST,
                ws_port="80",
                scheme="https",
                app_key=None,
            )
        self.assertEqual(ctx.exception.code, 11)

    def test_wrong_port_4430_not_accepted_as_443(self) -> None:
        bad = ECHO_JS_NUMERIC.replace("wsPort:443", 'wsPort:"4430"').replace(
            "wssPort:443", 'wssPort:"4430"'
        )
        with self.assertRaises(SystemExit) as ctx:
            hvl.validate_reverb_bundle(bad, ws_host=HOST, ws_port="443", scheme="https", app_key=None)
        self.assertEqual(ctx.exception.code, 11)

    def test_pusher_only_ports_without_reverb_block_fails(self) -> None:
        with self.assertRaises(SystemExit) as ctx:
            hvl.validate_reverb_bundle(
                "var cfg={wsPort:443,wssPort:443,wsHost:\"other.example\"}",
                ws_host=HOST,
                ws_port="443",
                scheme="https",
                app_key=None,
            )
        self.assertEqual(ctx.exception.code, 10)

    def test_wrong_host_in_reverb_block(self) -> None:
        bad = ECHO_JS_NUMERIC.replace(HOST, "wrong.example.com")
        with self.assertRaises(SystemExit) as ctx:
            hvl.validate_reverb_bundle(bad, ws_host=HOST, ws_port="443", scheme="https", app_key=None)
        self.assertEqual(ctx.exception.code, 10)

    def test_tls_disabled_on_https(self) -> None:
        bad = ECHO_JS_NUMERIC.replace("forceTLS:!0", "forceTLS:!1")
        with self.assertRaises(SystemExit) as ctx:
            hvl.validate_reverb_bundle(
                bad,
                ws_host=HOST,
                ws_port="443",
                scheme="https",
                app_key=None,
            )
        self.assertEqual(ctx.exception.code, 13)

    def test_tls_on_http_scheme(self) -> None:
        with self.assertRaises(SystemExit) as ctx:
            hvl.validate_reverb_bundle(
                ECHO_JS_NUMERIC,
                ws_host=HOST,
                ws_port="443",
                scheme="http",
                app_key=None,
            )
        self.assertEqual(ctx.exception.code, 13)

    def test_missing_app_key(self) -> None:
        with self.assertRaises(SystemExit) as ctx:
            hvl.validate_reverb_bundle(
                ECHO_JS_NUMERIC.replace(KEY, "other"),
                ws_host=HOST,
                ws_port="443",
                scheme="https",
                app_key=KEY,
            )
        self.assertEqual(ctx.exception.code, 14)

    def test_cli_exit_codes_preserved(self) -> None:
        self.assertEqual(run_reverb_cli(ECHO_JS_STRING_PORTS), 0)
        self.assertEqual(run_reverb_cli(ECHO_JS_NUMERIC, port="80"), 11)
        self.assertEqual(
            run_reverb_cli(ECHO_JS_NUMERIC.replace("forceTLS:!0", "forceTLS:!1")),
            13,
        )
        self.assertEqual(run_reverb_cli(ECHO_JS_NUMERIC, key="missing-key"), 14)


class LoopbackTests(unittest.TestCase):
    def test_lib_localhost_url_allowed(self) -> None:
        body = 'void new URL("http://localhost:65535/x");'
        self.assertEqual(hvl.find_configured_loopback_issues(body, "assets/lib.js"), [])

    def test_ws_host_loopback_flagged(self) -> None:
        body = 'wsHost:"127.0.0.1",wsPort:443'
        issues = hvl.find_configured_loopback_issues(body, "assets/echo.js")
        self.assertTrue(issues)


if __name__ == "__main__":
    unittest.main()