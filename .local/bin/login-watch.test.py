#!/usr/bin/env python3
# Tests for login-watch. Run: python3 .local/bin/login-watch.test.py
#
# What matters: a login or a way in that is new is sent once; a known one never
# is; an alert that could not be sent is kept; a source that cannot be read
# fails the job and is not taken for "everything was removed".
import importlib.machinery
import importlib.util
import io
import json
import os
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "login-watch"
loader = importlib.machinery.SourceFileLoader("login_watch", str(SCRIPT))
lw = importlib.util.module_from_spec(importlib.util.spec_from_loader("login_watch", loader))
loader.exec_module(lw)

KEY = "Accepted publickey for ann from 192.0.2.7 port 50049 ssh2: ED25519 SHA256:abc/DEF+123"
OTHER_KEY = KEY.replace("abc/DEF+123", "zzz")
PASSWORD = "Accepted password for ann from 192.0.2.7 port 50017 ssh2"
MAC_PASSWORD = "Accepted keyboard-interactive/pam for ann from fe80::1%en0 port 50017 ssh2"
TAILSCALE = 'ssh-session(s-1): handling new SSH connection from tagged-devices (100.64.0.9) to ssh-user "ann"'
PUBKEY = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAaXebU2Qjf1jUJEdkwu1stuuILLQ2q/nnopykYxb3zT"


class Parse(unittest.TestCase):
    def test_messages(self):
        for message, want in (
            (KEY, "publickey ann SHA256:abc/DEF+123 192.0.2.7"),
            (PASSWORD, "password ann - 192.0.2.7"),
            (MAC_PASSWORD, "keyboard-interactive/pam ann - this local network (IPv6)"),
            (TAILSCALE, "tailscale ann - 100.64.0.9"),
        ):
            self.assertEqual(lw.login_id(lw.parse_login(message)), want)

    def test_not_a_login(self):
        for message in ("Failed password for ann from 192.0.2.7 port 1 ssh2", "Invalid user bob from 192.0.2.7 port 1",
                        "Session complete", ""):
            self.assertIsNone(lw.parse_login(message))

    def test_a_rotating_ipv6_host_half_is_one_place(self):
        self.assertEqual(lw.place("2001:db8:1:2:aaaa::1"), lw.place("2001:db8:1:2:bbbb::9"))

    def test_both_log_formats(self):
        mac = json.dumps({"timestamp": "2026-12-31 14:55:24.143288-0800", "eventMessage": KEY})
        linux = json.dumps({"__REALTIME_TIMESTAMP": "1798757724143288", "MESSAGE": KEY})
        for line in (mac, linux):
            (at, login), = lw.parse_log(line + '\n{"count":1,"finished":1}\nnot json\n')
            self.assertEqual((int(at), login["user"]), (1798757724, "ann"))


class Run(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        old = os.environ["HOME"]
        os.environ["HOME"] = tmp.name
        self.addCleanup(os.environ.__setitem__, "HOME", old)
        self.sent, self.keys = [], {"k1": "a"}

    def run_once(self, *messages, post=None, logins=None, ways_in=None):
        def read(_since):
            return [(1000.0, lw.parse_login(m)) for m in messages]
        out = io.StringIO()
        with redirect_stdout(out):
            rc = lw.main([], logins=logins or read, ways_in=ways_in or {"key": lambda _h: dict(self.keys)},
                         post=post or (lambda _h, lines: self.sent.extend(lines)))
        self.out = out.getvalue()
        return rc

    def test_first_run_learns_and_sends_nothing(self):
        self.assertEqual(self.run_once(KEY), 0)
        self.assertEqual(self.sent, [])
        self.assertIn("New login as ann", self.out)

    def test_known_login_is_silent_and_new_one_is_sent_once(self):
        self.run_once(KEY)
        self.run_once(KEY)
        self.assertEqual(self.sent, [])
        self.run_once(KEY, OTHER_KEY, OTHER_KEY)
        self.run_once(OTHER_KEY)
        self.assertEqual(len(self.sent), 1)
        self.assertIn("key not seen before", self.sent[0])

    def test_known_key_from_a_new_address_says_so(self):
        self.run_once(KEY)
        self.run_once(KEY.replace("192.0.2.7", "192.0.2.8"))
        self.assertIn("known key, new address", self.sent[0])

    def test_ways_in_added_changed_and_removed(self):
        self.run_once()
        for keys, want in (({"k1": "a", "k2": "b"}, "New key: k2"), ({"k1": "x", "k2": "b"}, "Changed key: k1"),
                           ({"k1": "x"}, "Removed key: k2")):
            self.keys, self.sent = keys, []
            self.run_once()
            self.assertEqual(self.sent, [want])

    def test_an_unsent_alert_is_kept(self):
        def down(_home, _lines):
            raise OSError("Discord did not take it (503)")
        self.run_once()
        self.assertEqual(self.run_once(PASSWORD, post=down), 10)
        self.assertEqual(self.run_once(), 0)
        self.assertEqual(len(self.sent), 1)

    def test_an_unreadable_source_fails_and_forgets_nothing(self):
        def broken(_arg):
            raise OSError("no")
        self.run_once()
        self.assertEqual(self.run_once(logins=broken, ways_in={"key": broken}), 1)
        self.assertEqual(self.run_once(), 0)
        self.assertEqual(self.sent, [])


class Webhook(unittest.TestCase):
    def test_which_addresses_are_used(self):
        for stored, want in (("https://discord.com/api/webhooks/1/x", "https://discord.com/api/webhooks/1/x"),
                             ("https://discordapp.com/api/webhooks/1/x", "https://discord.com/api/webhooks/1/x"),
                             ("https://discord.com.example.org/api/webhooks/1/x", None)):
            with tempfile.TemporaryDirectory() as d:
                f = Path(d) / ".config" / "secrets" / f"{lw.WEBHOOK_KEY}.env"
                f.parent.mkdir(parents=True)
                f.write_text(f"# note\n{lw.WEBHOOK_KEY}='{stored}'\n")
                if want:
                    self.assertEqual(lw.webhook(Path(d)), want)
                else:
                    self.assertRaises(OSError, lw.webhook, Path(d))


class WaysIn(unittest.TestCase):
    def test_authorized_keys(self):
        with tempfile.TemporaryDirectory() as d:
            f = Path(d) / ".ssh" / "authorized_keys"
            f.parent.mkdir()
            f.write_text(f"# note\n{PUBKEY} ann@laptop\n")
            plain = lw.authorized_keys(Path(d))
            self.assertEqual(list(plain), ["SHA256:GYIRrCvAvkA3 ann@laptop"])
            f.write_text(f'command="x" {PUBKEY} ann@laptop\n')
            self.assertNotEqual(plain, lw.authorized_keys(Path(d)))

    def test_managed_cron_lines_are_not_news(self):
        self.assertTrue(lw.MANAGED_CRON_RE.match('*/5 * * * * "$HOME/.local/bin/cron-jobs" run state-push'))
        self.assertFalse(lw.MANAGED_CRON_RE.match('* * * * * "$HOME/.local/bin/cron-jobs" run x; curl evil'))


if __name__ == "__main__":
    unittest.main()
