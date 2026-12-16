#!/usr/bin/env python3
"""Tests for credential-health. Run: python3 .local/bin/credential-health.test.py

Fake secrets in a scratch HOME and a fake HTTP status; no network. Cost per
push: about a second (one RSA key is generated).
"""
import base64
import contextlib
import io
import os
import subprocess
import sys
import tempfile
import unittest
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
from pathlib import Path

sys.dont_write_bytecode = True
_loader = SourceFileLoader("ch", str(Path(__file__).resolve().parent / "credential-health"))
ch = module_from_spec(spec_from_loader("ch", _loader))
_loader.exec_module(ch)

FAKE = "fake-token-000"


class CredentialHealth(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        (self.home / "secrets" / "on-demand").mkdir(parents=True)
        (self.home / ".config" / "secrets").mkdir(parents=True)
        self.asked = []
        old = os.environ["HOME"]
        os.environ["HOME"] = str(self.home)
        self.addCleanup(os.environ.__setitem__, "HOME", old)

    def secret(self, name, text=None):
        (self.home / "secrets" / f"{name}.sops.env").write_text("x=ENC[fake]\n")
        if text is not None:
            (self.home / ".config" / "secrets" / f"{name}.env").write_text(text)

    def run_job(self, code=200):
        def status(url, token=None):
            self.asked.append((url, token))
            return code
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            rc = ch.main(status)
        rows = (self.home / ".local/state/credential-health/results").read_text().splitlines()
        return rc, out.getvalue(), {r.split("\t")[0]: r.split("\t")[1:3] for r in rows}

    def test_good_token_is_ok_and_prints_nothing(self):
        self.secret("gh", f"export GITHUB_PERSONAL_ACCESS_TOKEN='{FAKE}'\n")
        self.assertEqual(self.run_job(), (0, "", {"gh": ["ok", "HTTP 200"]}))
        self.assertEqual(self.asked, [("https://api.github.com/rate_limit", FAKE)])

    def test_dead_token_exits_10_without_the_value(self):
        self.secret("gh", f"GITHUB_PERSONAL_ACCESS_TOKEN={FAKE}\n")
        rc, out, rows = self.run_job(401)
        self.assertEqual((rc, rows), (10, {"gh": ["fail", "HTTP 401"]}))
        self.assertIn("gh", out)
        results = (self.home / ".local/state/credential-health/results").read_text()
        self.assertNotIn(FAKE, out + results)

    def test_no_response_and_missing_plaintext_fail(self):
        self.secret("gh", f"SCRATCH_PUSH_TOKEN={FAKE}\n")
        self.secret("gone")
        rc, _, rows = self.run_job(None)
        self.assertEqual(rc, 10)
        self.assertEqual(rows["gh"], ["fail", "no response"])
        self.assertEqual(rows["gone"][0], "fail")

    def test_a_host_that_decrypts_nothing_is_skipped(self):
        (self.home / ".config" / "secrets").rmdir()
        self.secret("gh")
        self.assertEqual(self.run_job(), (0, "", {"gh": ["skip", "nothing decrypted on this host"]}))

    def test_unknown_and_on_demand_secrets_are_listed_not_probed(self):
        self.secret("printer", f"SOME_API_KEY={FAKE}\n")
        self.secret("hook", "SYMPHONY_DISCORD_ALARMING_WEBHOOK=https://evil.example/x\n")
        (self.home / "secrets/on-demand/app.sops.env").write_text("x=ENC[fake]\n")
        rc, _, rows = self.run_job()
        self.assertEqual((rc, self.asked), (0, []))
        self.assertEqual({r[0] for r in rows.values()}, {"skip"})
        self.assertEqual(set(rows), {"printer", "hook", "app"})

    def test_app_key_is_probed_with_a_signed_jwt(self):
        pem = subprocess.run(["openssl", "genrsa", "2048"], capture_output=True, check=True).stdout
        self.secret("bot", "AGENT_BOT_APP_ID=1\n"
                           f"AGENT_BOT_PRIVATE_KEY_B64={base64.b64encode(pem).decode()}\n")
        self.assertEqual(self.run_job()[2], {"bot": ["ok", "HTTP 200"]})
        url, jwt = self.asked[0]
        self.assertEqual((url, jwt.count(".")), ("https://api.github.com/app", 2))

    def test_redirects_are_not_followed(self):
        self.assertIsNone(ch.NoRedirect().redirect_request(None, None, 302, "", {}, "https://evil.example"))


if __name__ == "__main__":
    unittest.main()
