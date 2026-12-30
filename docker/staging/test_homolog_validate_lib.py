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

ECHO_JS = (
    'window.Echo=new function(){this.opts={broadcaster:"reverb",key:"test_public_reverb_key",'
    'wsHost:"homolog-nexshape.paivatech.com.br",wsPort:443,wssPort:443,forceTLS:!0,'
    'enabledTransports:["ws","wss"]};};'
)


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


class ReverbBundleTests(unittest.TestCase):
    def test_valid_bundle(self) -> None:
        hvl.validate_reverb_bundle(
            ECHO_JS,
            ws_host="homolog-nexshape.paivatech.com.br",
            ws_port="443",
            scheme="https",
            app_key="test_public_reverb_key",
        )

    def test_wrong_port(self) -> None:
        with self.assertRaises(SystemExit) as ctx:
            hvl.validate_reverb_bundle(
                ECHO_JS,
                ws_host="homolog-nexshape.paivatech.com.br",
                ws_port="80",
                scheme="https",
                app_key=None,
            )
        self.assertEqual(ctx.exception.code, 11)

    def test_tls_disabled_on_https(self) -> None:
        bad = ECHO_JS.replace("forceTLS:!0", "forceTLS:!1")
        with self.assertRaises(SystemExit) as ctx:
            hvl.validate_reverb_bundle(
                bad,
                ws_host="homolog-nexshape.paivatech.com.br",
                ws_port="443",
                scheme="https",
                app_key=None,
            )
        self.assertEqual(ctx.exception.code, 13)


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