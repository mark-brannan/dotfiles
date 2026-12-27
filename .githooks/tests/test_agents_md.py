#!/usr/bin/env python3
"""Tests for .githooks/checks/agents_md.py, committing through dispatch.

Run: python3 .githooks/tests/test_agents_md.py
"""
import os
import shutil
import subprocess
import tempfile
import unittest

GITHOOKS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT, NESTED = "CLAUDE.md", ".claude/CLAUDE.md"
MINE = "https://github.com/mark-brannan/r.git"
OK = {"AGENTS.md": "x\n", ROOT: "@AGENTS.md\n"}
BAD = {"AGENTS.md": "x\n", ROOT: "# rules\n"}


class AgentsMd(unittest.TestCase):

    def commit(self, files, origin=MINE, worktree=None):
        """Stage files, then overwrite with `worktree`, then commit: (rc, stderr)."""
        tmp = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, tmp)
        env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        env.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1", XDG_CONFIG_HOME=tmp)

        def git(*args):
            return subprocess.run(
                ["git", "-C", tmp, "-c", "core.hooksPath=" + GITHOOKS, "-c", "user.name=t",
                 "-c", "user.email=t@example.invalid", "-c", "commit.gpgsign=false", *args],
                env=env, capture_output=True, text=True)

        def write(contents):
            for name, text in contents.items():
                path = os.path.join(tmp, name)
                os.makedirs(os.path.dirname(path), exist_ok=True)
                with open(path, "w", newline="") as f:
                    f.write(text)

        git("init", "-q")
        if origin:
            git("remote", "add", "origin", origin)
        write({**files, "other": "o\n"})
        git("add", "-A")
        write(worktree or {})
        r = git("commit", "-qm", "c")
        return r.returncode, r.stderr

    def passes(self, files, **kw):
        rc, err = self.commit(files, **kw)
        self.assertEqual(rc, 0, err)

    def refused(self, files, where, **kw):
        rc, err = self.commit(files, **kw)
        self.assertNotEqual(rc, 0)
        self.assertIn("githooks: " + where + ":", err)

    def test_passes(self):
        for name, files in {
            "neither file": {},
            "root import": OK,
            "no final newline": {"AGENTS.md": "x\n", ROOT: "@AGENTS.md"},
            "CRLF": {"AGENTS.md": "x\n", ROOT: "@AGENTS.md\r\n"},
            ".claude import": {"AGENTS.md": "x\n", NESTED: "@../AGENTS.md\n"},
        }.items():
            with self.subTest(name):
                self.passes(files)

    def test_refused(self):
        for name, files, where in [
            ("prose pointer", {"AGENTS.md": "x\n", ROOT: "See AGENTS.md.\n"}, ROOT),
            ("import plus content", {"AGENTS.md": "x\n", ROOT: "@AGENTS.md\n\nmore\n"}, ROOT),
            ("content, no AGENTS.md", {ROOT: "# rules\n"}, ROOT),
            ("import of a missing file", {ROOT: "@AGENTS.md\n"}, ROOT),
            ("AGENTS.md alone", {"AGENTS.md": "x\n"}, "AGENTS.md"),
            ("wrong path from .claude", {"AGENTS.md": "x\n", NESTED: "@AGENTS.md\n"}, NESTED),
        ]:
            with self.subTest(name):
                self.refused(files, where)

    def test_reads_the_index_not_the_working_tree(self):
        self.refused(BAD, ROOT, worktree=OK)
        self.passes(OK, worktree=BAD)

    def test_only_mark_brannan_origins(self):
        for origin in ("git@github.com:mark-brannan/r.git", "ssh://git@github.com/Mark-Brannan/r"):
            with self.subTest(origin):
                self.refused(BAD, ROOT, origin=origin)
        for origin in (None, "https://github.com/someone/r", "https://example.com/mark-brannan/r",
                       "https://github.com/not-mark-brannan/r"):
            with self.subTest(origin):
                self.passes(BAD, origin=origin)

    def test_the_user_level_file_is_exempt_in_its_own_repo_only(self):
        claude = "https://github.com/mark-brannan/claude"
        files = {**BAD, NESTED: "@../AGENTS.md\n"}
        self.passes(files, origin=claude)
        self.refused(files, ROOT)
        self.refused({**files, NESTED: "prose\n"}, NESTED, origin=claude)


if __name__ == "__main__":
    unittest.main()
