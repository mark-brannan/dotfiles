#!/usr/bin/env python3
# Tests for login-watch. Run: python3 .local/bin/login-watch.test.py
#
# What matters: a login or a way in that is new is noted once; a known one never
# is; it opens no network connection; a source that cannot be read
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
from unittest import mock

SCRIPT = Path(__file__).resolve().parent / "login-watch"
loader = importlib.machinery.SourceFileLoader("login_watch", str(SCRIPT))
lw = importlib.util.module_from_spec(importlib.util.spec_from_loader("login_watch", loader))
loader.exec_module(lw)

KEY = "Accepted publickey for ann from 192.0.2.7 port 50049 ssh2: ED25519 SHA256:abc/DEF+123"
OTHER_KEY = KEY.replace("abc/DEF+123", "zzz")
PASSWORD = "Accepted password for ann from 192.0.2.7 port 50017 ssh2"
MAC_PASSWORD = "Accepted keyboard-interactive/pam for ann from fe80::1%en0 port 50017 ssh2"
TAILSCALE = 'ssh-session(s-1): handling new SSH connection from tagged-devices (100.64.0.9) to ssh-user "ann"'
PUBKEY = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAABAgMEBQYHCAkKCwwNDg8QERITFBUWFxgZGhscHR4f"  # made up: bytes 0 to 31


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
        self.keys = {"k1": "a"}

    def run_once(self, *messages, logins=None, ways_in=None):
        def read(_since):
            return [(1000.0, lw.parse_login(m)) for m in messages]
        out = io.StringIO()
        with redirect_stdout(out):
            rc = lw.main([], logins=logins or read, ways_in=ways_in or {"key": lambda _h: dict(self.keys)})
        self.out = out.getvalue()
        return rc

    @property
    def noted(self):
        log = self.home / ".local/state/login-watch/alerts.log"
        return [line.split("  ", 1)[1] for line in log.read_text().splitlines()] if log.exists() else []

    def test_first_run_learns_and_notes_nothing(self):
        self.assertEqual(self.run_once(KEY), 0)
        self.assertEqual(self.noted, [])
        self.assertIn("New login as ann", self.out)

    def test_known_login_is_silent_and_new_one_is_noted_once(self):
        self.run_once(KEY)
        self.run_once(KEY)
        self.assertEqual(self.noted, [])
        self.run_once(KEY, OTHER_KEY, OTHER_KEY)
        self.run_once(OTHER_KEY)
        self.assertEqual(len(self.noted), 1)
        self.assertIn("key not seen before", self.noted[0])

    def test_known_key_from_a_new_address_says_so(self):
        self.run_once(KEY)
        self.run_once(KEY.replace("192.0.2.7", "192.0.2.8"))
        self.assertIn("known key, new address", self.noted[0])

    def test_ways_in_added_changed_and_removed(self):
        self.run_once()
        for keys, want in (({"k1": "a", "k2": "b"}, "New key: k2"), ({"k1": "x", "k2": "b"}, "Changed key: k1"),
                           ({"k1": "x"}, "Removed key: k2")):
            self.keys = keys
            self.run_once()
            self.assertEqual(self.noted[-1], want)

    def test_an_unreadable_source_fails_and_forgets_nothing(self):
        def broken(_arg):
            raise OSError("no")
        self.run_once()
        self.assertEqual(self.run_once(logins=broken, ways_in={"key": broken}), 1)
        self.assertEqual(self.run_once(), 0)
        self.assertEqual(self.noted, [])


class Quiet(unittest.TestCase):
    def test_it_has_no_way_to_message_anyone(self):
        for word in ("urllib", "socket", "requests", "http", "webhook", "curl", "sendmail"):
            self.assertNotIn(word, SCRIPT.read_text())


class HiddenJournal(unittest.TestCase):
    def test_a_journal_it_may_not_see_is_a_failure(self):
        hint = "Hint: You are currently not seeing messages from other users and the system."
        done = lw.subprocess.CompletedProcess([], 0, "", hint)
        with mock.patch.object(lw.subprocess, "run", return_value=done):
            self.assertRaises(OSError, lw.read_logins, 0)


class WaysIn(unittest.TestCase):
    def test_a_job_switched_on_by_a_link_is_seen(self):
        with tempfile.TemporaryDirectory() as d:
            wants = Path(d) / "multi-user.target.wants"
            wants.mkdir()
            (wants / "x.service").symlink_to("/opt/x.service")
            (wants / "snap.y.service").symlink_to("/opt/y")
            found = lw.files(Path(d), skip=lambda p: p.name.startswith("snap."))
            self.assertEqual(found, {str(wants / "x.service"): "-> /opt/x.service"})

    def test_authorized_keys(self):
        with tempfile.TemporaryDirectory() as d:
            f = Path(d) / ".ssh" / "authorized_keys"
            f.parent.mkdir()
            f.write_text(f"# note\n{PUBKEY} ann@laptop\n")
            plain = lw.authorized_keys(Path(d))
            self.assertEqual(list(plain), ["SHA256:ZkAslGjFiUHd ann@laptop"])
            f.write_text(f'command="x" {PUBKEY} ann@laptop\n')
            self.assertNotEqual(plain, lw.authorized_keys(Path(d)))

    def test_managed_cron_lines_are_not_news(self):
        self.assertTrue(lw.MANAGED_CRON_RE.match('*/5 * * * * "$HOME/.local/bin/cron-jobs" run state-push'))
        self.assertFalse(lw.MANAGED_CRON_RE.match('* * * * * "$HOME/.local/bin/cron-jobs" run x; curl evil'))


if __name__ == "__main__":
    unittest.main()
