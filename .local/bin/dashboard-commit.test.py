#!/usr/bin/env python3
"""Tests for dashboard-commit, in a throwaway home and state repo.

Run: python3 ~/.local/bin/dashboard-commit.test.py
"""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "dashboard-commit"
PAGE = "state/complexity/README.md"

# The two names the script takes from ~/.claude/lib/state.py, which is not in this repo.
STATE = """import contextlib, os
def state_repo():
    return os.environ["HOME"] + "/repo"
@contextlib.contextmanager
def push_lock(secs=0, repo=None):
    yield not os.path.exists(repo + "/.git/held")
"""
DASHBOARD = """#!/bin/sh
[ -z "$PAGE_FAILS" ] || { echo "page trouble" >&2; exit 1; }
mkdir -p "$HOME/repo/state/complexity"
echo "$PAGE_TEXT" > "$HOME/repo/state/complexity/README.md"
echo "$HOME/repo/state/complexity/README.md"
"""


class DashboardCommit(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.repo = self.home / "repo"
        for path, text in ((".claude/lib/state.py", STATE), (".claude/bin/project-dashboard", DASHBOARD)):
            f = self.home / path
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(text)
        (self.home / ".claude/bin/project-dashboard").chmod(0o755)
        self.env = {"HOME": str(self.home), "PATH": os.environ["PATH"], "GIT_CONFIG_NOSYSTEM": "1",
                    "PYTHONDONTWRITEBYTECODE": "1"}
        self.repo.mkdir()
        self.git("init", "-q", "-b", "main")
        for k, v in (("user.email", "t@t"), ("user.name", "t"), ("commit.gpgsign", "false")):
            self.git("config", k, v)
        (self.repo / "other").write_text("one\n")
        self.git("add", "other")
        self.git("commit", "-q", "-m", "base")

    def git(self, *args):
        return subprocess.run(["git", "-C", str(self.repo), *args], check=True, capture_output=True,
                              text=True, env=self.env).stdout

    def run_it(self, text="first", **env):
        return subprocess.run([str(SCRIPT), "complexity"], capture_output=True, text=True,
                              env={**self.env, "PAGE_TEXT": text, **env})

    def commits(self):
        return int(self.git("rev-list", "--count", "HEAD"))

    def test_commits_the_page_alone_new_then_changed(self):
        (self.repo / "other").write_text("staged\n")
        self.git("add", "other")
        (self.repo / "other").write_text("unstaged\n")
        (self.repo / "loose").write_text("x\n")
        for n, text in ((2, "first"), (3, "second")):
            r = self.run_it(text)
            self.assertEqual((r.returncode, r.stdout, r.stderr), (0, "", ""))
            self.assertEqual(self.commits(), n)
            self.assertEqual(self.git("show", "--name-only", "--format=", "HEAD").split(), [PAGE])
        self.assertEqual(self.git("status", "--porcelain").splitlines(), ["MM other", "?? loose"])

    def test_an_unchanged_page_makes_no_commit(self):
        self.run_it()
        r = self.run_it()
        self.assertEqual((r.returncode, r.stdout, r.stderr, self.commits()), (0, "", "", 2))

    def test_what_stops_the_commit_is_said_and_nothing_is_committed(self):
        for name, said in (("index.lock", "index.lock"), ("held", "push lock")):
            with self.subTest(name):
                (self.repo / ".git" / name).write_text("")
                r = self.run_it(name)
                (self.repo / ".git" / name).unlink()
                self.assertEqual((r.returncode, self.commits()), (1, 1))
                self.assertIn(said, r.stderr)
        self.git("checkout", "-q", "--detach")
        r = self.run_it()
        self.assertEqual((r.returncode, self.commits()), (1, 1))
        self.assertIn("no branch", r.stderr)

    def test_a_failed_page_commits_nothing_and_keeps_its_stderr(self):
        r = self.run_it(PAGE_FAILS="1")
        self.assertEqual((r.returncode, r.stderr, self.commits()), (1, "page trouble\n", 1))


if __name__ == "__main__":
    unittest.main()
