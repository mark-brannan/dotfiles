#!/usr/bin/env python3
# Tests for cron-jobs. Run: python3 .local/bin/cron-jobs.test.py
#
# What matters: install rewrites only its own crontab block, keeps every
# foreign line, drops the old dotfiles-sync line, writes nothing when nothing
# changed or the list is malformed, honours host=, and retires a linked
# systemd timer; run logs, records .last, kills a timed-out process group and
# skips while a previous run holds the lock. crontab, hostname and systemctl
# are stubs on PATH, over a temp HOME.
import fcntl
import json
import os
import re
import subprocess
import tempfile
import sys
import time
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "cron-jobs"

CRONTAB = """#!/bin/sh
f="$HOME/crontab.txt"
[ "$1" = "${CRONTAB_HANG:-none}" ] && exec sleep 30
[ "$1" = "${CRONTAB_FAIL:-none}" ] && { echo "${CRONTAB_MSG:-crontab: tmp/tmp.1: Interrupted system call}" >&2; exit 1; }
case "$1" in
-l) [ -f "$f" ] || { echo "no crontab for test" >&2; exit 1; }; cat "$f" ;;
-) cat > "$f"; echo x >> "$HOME/crontab.writes" ;;
esac
"""
HOSTNAME = '#!/bin/sh\necho "${FAKE_HOST:-otherbox}"\n'
SYSTEMCTL = """#!/bin/sh
echo "$*" >> "$HOME/systemctl.log"
if [ "$2" = show ]; then
  for a; do u=$a; done
  if grep -qx "$u" "$HOME/units-known" 2>/dev/null; then echo LoadState=loaded; echo ActiveState=active
  else echo LoadState=not-found; echo ActiveState=inactive; fi
fi
exit 0
"""
BEGIN = "# BEGIN jobs (managed by ~/.local/bin/cron-jobs from ~/.config/jobs; edit that file)"

LIST = """# comment
alpha  1m              */5 * * * *  echo alpha
beta   1m  host=BoxA,boxb  0 */6 * * *  echo beta
"""


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        self.bin = self.home / "stubs"
        self.bin.mkdir()
        for name, body in (("crontab", CRONTAB), ("hostname", HOSTNAME), ("systemctl", SYSTEMCTL)):
            p = self.bin / name
            p.write_text(body)
            p.chmod(0o755)
        (self.home / ".config").mkdir()
        self.write_list(LIST)
        # COVERAGE_* goes through, or CI's report misses the script.
        cov = {k: v for k, v in os.environ.items() if k.startswith("COVERAGE_")}
        self.env = {"HOME": str(self.home), "PATH": f"{self.bin}:/usr/bin:/bin", **cov}

    def tearDown(self):
        self.tmp.cleanup()

    def write_list(self, text):
        (self.home / ".config" / "jobs").write_text(text)

    def jobs(self, *args, **env):
        return subprocess.run([sys.executable, str(SCRIPT), *args], capture_output=True, text=True,
                              env={**self.env, **env}, timeout=60)

    def crontab(self):
        return (self.home / "crontab.txt").read_text()

    def set_crontab(self, text):
        (self.home / "crontab.txt").write_text(text)

    def writes(self):
        p = self.home / "crontab.writes"
        return len(p.read_text().splitlines()) if p.exists() else 0


class Install(Base):
    def test_empty_crontab_gets_the_block(self):
        r = self.jobs("install")
        self.assertEqual(r.returncode, 0, r.stderr)
        lines = self.crontab().splitlines()
        self.assertEqual(lines[0], BEGIN)
        self.assertIn('*/5 * * * * "$HOME/.local/bin/cron-jobs" run alpha', lines)
        self.assertEqual(lines[-1], "# END jobs")

    def test_second_install_writes_nothing(self):
        self.jobs("install")
        self.jobs("install")
        self.assertEqual(self.writes(), 1)

    def test_foreign_lines_kept_and_block_replaced_in_place(self):
        self.set_crontab(f"MAILTO=x\n0 1 * * * echo before\n{BEGIN}\n1 1 * * * stale run\n# END jobs\n"
                         "0 2 * * * echo after # not ours\n")
        self.jobs("install")
        lines = self.crontab().splitlines()
        self.assertEqual(lines[:3], ["MAILTO=x", "0 1 * * * echo before", BEGIN])
        self.assertEqual(lines[-1], "0 2 * * * echo after # not ours")
        self.assertNotIn("1 1 * * * stale run", lines)

    def test_old_dotfiles_sync_line_removed(self):
        self.set_crontab("0 1 * * * echo keep\n*/5 * * * * /h/.local/bin/dotfiles-sync.sh # dotfiles-sync\n")
        r = self.jobs("install")
        self.assertNotIn("# dotfiles-sync\n", self.crontab())
        self.assertIn("0 1 * * * echo keep", self.crontab())
        self.assertIn("old dotfiles-sync line", r.stdout)

    def test_malformed_line_refused_naming_it_and_nothing_written(self):
        self.set_crontab("0 1 * * * echo keep\n")
        for bad in ("gamma 1m */5 * * *\n", "gamma 0m */5 * * * * true\n", "gamma 5x */5 * * * * true\n",
                    "alpha 1m */5 * * * * true\n", "gamma 1m host= */5 * * * * true\n"):
            with self.subTest(bad=bad):
                self.write_list(LIST + bad)
                r = self.jobs("install")
                self.assertEqual(r.returncode, 1)
                self.assertIn(":4:", r.stderr)
                self.assertIn(bad.strip(), r.stderr)
                self.assertEqual(self.writes(), 0)

    def test_host_filter(self):
        self.jobs("install", FAKE_HOST="otherbox")
        self.assertNotIn("run beta", self.crontab())
        self.jobs("install", FAKE_HOST="BOXA")
        self.assertIn('0 */6 * * * "$HOME/.local/bin/cron-jobs" run beta', self.crontab())

    def test_linked_systemd_units_retired_tracked_files_left(self):
        unit_dir = self.home / ".config" / "systemd" / "user"
        unit_dir.mkdir(parents=True)
        target = self.home / "repo-alpha.timer"
        target.write_text("[Timer]\n")
        (unit_dir / "alpha.timer").symlink_to(target)
        (unit_dir / "alpha.service").write_text("[Service]\n")
        (self.home / "units-known").write_text("alpha.timer\n")
        r = self.jobs("install")
        log = (self.home / "systemctl.log").read_text()
        self.assertIn("--user disable --now alpha.timer", log)
        self.assertNotIn("disable --now beta.timer", log)
        self.assertFalse((unit_dir / "alpha.timer").exists())
        self.assertTrue((unit_dir / "alpha.service").exists())
        self.assertIn("disabled alpha.timer", r.stdout)

    def test_a_blocked_crontab_times_out_loud(self):
        for arg in ("-l", "-"):
            with self.subTest(arg=arg):
                start = time.monotonic()
                r = self.jobs("install", CRONTAB_HANG=arg, CRON_JOBS_CRONTAB_TIMEOUT="1")
                self.assertLess(time.monotonic() - start, 10)
                self.assertEqual(r.returncode, 1)
                self.assertIn(f"crontab {arg} timed out after 1s", r.stderr)
                self.assertEqual(len(r.stderr.strip().splitlines()), 1)
                self.assertEqual(self.writes(), 0)

    def test_a_failed_write_is_named(self):
        r = self.jobs("install", CRONTAB_FAIL="-")
        self.assertEqual(r.returncode, 1)
        self.assertIn("crontab - failed: crontab: tmp/tmp.1: Interrupted system call", r.stderr)
        self.assertEqual(len(r.stderr.strip().splitlines()), 1)

    def test_a_rejected_crontab_gets_no_permission_hint(self):
        r = self.jobs("install", CRONTAB_FAIL="-", CRONTAB_MSG="crontab: errors in crontab file, can't install")
        self.assertEqual(r.returncode, 1)
        self.assertIn("errors in crontab file", r.stderr)
        self.assertNotIn("Full Disk Access", r.stderr)

    @unittest.skipUnless(sys.platform == "darwin", "the hint is macOS only")
    def test_the_measured_denial_gets_the_hint(self):
        r = self.jobs("install", CRONTAB_FAIL="-")
        self.assertIn("Full Disk Access", r.stderr)

    def test_quiet_prints_nothing(self):
        r = self.jobs("install", "--quiet")
        self.assertEqual((r.returncode, r.stdout), (0, ""))


class Run(Base):
    def state(self, name):
        return self.home / ".local" / "state" / "jobs" / name

    def test_run_logs_and_records_last(self):
        self.write_list("hi 1m * * * * *  echo out; echo err >&2; exit 3\n")
        r = self.jobs("run", "hi")
        self.assertEqual(r.returncode, 3)
        log = self.state("hi.log").read_text()
        self.assertRegex(log.splitlines()[0], r"^=== \d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ hi$")
        self.assertIn("out\nerr\n", log)
        last = json.loads(self.state("hi.last").read_text())
        self.assertEqual((last["name"], last["exit"], last["timed_out"]), ("hi", 3, False))
        self.assertTrue(last["started"] <= last["ended"])

    def test_tilde_and_path(self):
        self.write_list("hi 1m * * * * *  echo ~; echo $PATH\n")
        self.jobs("run", "hi")
        log = self.state("hi.log").read_text()
        self.assertIn(f"{self.home}\n{self.home}/.claude/bin:{self.home}/.local/bin:", log)

    def test_claude_gets_a_temp_folder_of_the_users_own(self):
        self.write_list("hi 1m * * * * *  [ -O \"$CLAUDE_CODE_TMPDIR\" ] && echo \"tmp=$CLAUDE_CODE_TMPDIR\"\n")
        self.jobs("run", "hi")
        self.assertIn(f"tmp={self.home}/.local/state/claude-tmpdir\n", self.state("hi.log").read_text())
        self.jobs("run", "hi", CLAUDE_CODE_TMPDIR=f"{self.home}/other")
        self.assertIn(f"tmp={self.home}/other\n", self.state("hi.log").read_text())

    def test_a_temp_folder_that_cannot_be_made_stops_no_job(self):
        self.write_list("hi 1m * * * * *  echo ran\n")
        (self.home / "file").write_text("")
        r = self.jobs("run", "hi", CLAUDE_CODE_TMPDIR=f"{self.home}/file/tmp")
        self.assertEqual(r.returncode, 0)
        log = self.state("hi.log").read_text()
        self.assertIn("\nnote: no Claude temp folder: ", log)
        self.assertIn("\nran\n", log)

    def test_gh_token_from_the_secrets(self):
        self.write_list("hi 1m * * * * *  echo \"tok=${GH_TOKEN:-none}\"\nstate-push 1m * * * * *  echo \"tok=${GH_TOKEN:-none}\"\n")
        self.jobs("run", "hi")
        self.assertIn("tok=none\n", self.state("hi.log").read_text())
        sec = self.home / ".config" / "secrets"
        sec.mkdir()
        (sec / "github-token.env").write_text("# written by yadm bootstrap\nGITHUB_PERSONAL_ACCESS_TOKEN=read_x\n")
        (sec / "SCRATCH_PUSH_TOKEN.env").write_text("SCRATCH_PUSH_TOKEN=push_x\n")
        self.jobs("run", "hi")
        self.assertIn("tok=read_x\n", self.state("hi.log").read_text())
        self.jobs("run", "state-push")
        self.assertIn("tok=push_x\n", self.state("state-push.log").read_text())
        self.jobs("run", "hi", GH_TOKEN="from-env")
        self.assertIn("tok=from-env\n", self.state("hi.log").read_text())

    def test_needs_a_hand_never_gets_a_gh_token(self):
        self.write_list("needs-a-hand 1m * * * * *  echo \"tok=${GH_TOKEN:-none}\"\n")
        sec = self.home / ".config" / "secrets"
        sec.mkdir()
        (sec / "github-token.env").write_text("GITHUB_PERSONAL_ACCESS_TOKEN=read_x\n")
        for env in ({}, {"GH_TOKEN": "from-env"}):
            with self.subTest(env=env):
                self.jobs("run", "needs-a-hand", **env)
                log = self.state("needs-a-hand.log").read_text().splitlines()
                self.assertEqual([l for l in log if l.startswith("tok=")][-1], "tok=none")

    def test_timeout_kills_the_process_group(self):
        marker = self.home / "survived"
        self.write_list(f"slow 1s * * * * *  (sleep 3; touch {marker}) & sleep 30\n")
        t0 = time.monotonic()
        r = self.jobs("run", "slow")
        self.assertLess(time.monotonic() - t0, 10)
        self.assertEqual(r.returncode, 124)
        self.assertTrue(json.loads(self.state("slow.last").read_text())["timed_out"])
        time.sleep(3.5)
        self.assertFalse(marker.exists(), "a child of the timed-out job outlived it")

    def test_grandchild_ignoring_term_is_killed(self):
        marker = self.home / "survived"
        self.write_list(f"slow 1s * * * * *  (trap '' TERM; sleep 3; touch {marker}) & sleep 30\n")
        r = self.jobs("run", "slow")
        self.assertEqual(r.returncode, 124)
        time.sleep(3.5)
        self.assertFalse(marker.exists(), "a grandchild that ignores SIGTERM outlived the timeout")

    def test_a_bad_line_stops_only_itself(self):
        self.write_list("bad 0m * * * * * true\nhi 1m * * * * *  echo ran\n")
        r = self.jobs("run", "hi")
        self.assertEqual(r.returncode, 0, r.stderr)
        log = self.state("hi.log").read_text()
        self.assertIn("ran\n", log)
        self.assertIn(":1:", log)
        self.assertEqual(self.jobs("run", "bad").returncode, 2)

    def test_held_lock_skips(self):
        self.write_list("hi 1m * * * * *  touch ran\n")
        self.state("").mkdir(parents=True)
        with open(self.state("hi.lock"), "w") as held:
            fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
            r = self.jobs("run", "hi")
        self.assertEqual(r.returncode, 0)
        self.assertFalse((self.home / "ran").exists())
        self.assertIn("still running, skipped", self.state("hi.log").read_text())

    def test_log_capped_keeping_the_tail(self):
        self.write_list("big 1m * * * * *  echo newest\n")
        self.state("").mkdir(parents=True)
        self.state("big.log").write_text("old line\n" * 150_000)
        self.jobs("run", "big")
        log = self.state("big.log").read_text()
        self.assertLessEqual(len(log), 1_000_000)
        self.assertIn("newest", log)

    def test_unknown_job(self):
        self.assertEqual(self.jobs("run", "nope").returncode, 2)


class RealList(Base):
    LIST = SCRIPT.parent.parent.parent / ".config" / "jobs"

    def test_the_shipped_list_parses_strictly(self):
        self.write_list(self.LIST.read_text())
        self.assertEqual(self.jobs("install").returncode, 0)

    def test_state_push_without_a_state_repo_is_not_a_failure(self):
        self.write_list(self.LIST.read_text())
        stub = self.home / ".claude" / "bin" / "state-push"
        stub.parent.mkdir(parents=True)
        for code, want in ((2, 0), (1, 1), (0, 0)):
            with self.subTest(code=code):
                stub.write_text(f"#!/bin/sh\nexit {code}\n")
                stub.chmod(0o755)
                self.assertEqual(self.jobs("run", "state-push").returncode, want)

    def paced_run(self, paced, dashboard="exit 0", timeout=None):
        text = self.LIST.read_text()
        if timeout:
            text, n = re.subn(r"(?m)^(paced-run-complexity\s+)\S+", rf"\g<1>{timeout}", text)
            self.assertEqual(n, 1)
        self.write_list(text)
        bin_ = self.home / ".claude" / "bin"
        bin_.mkdir(parents=True, exist_ok=True)
        for name, body in (("paced-run", paced), ("project-dashboard", f'echo "$*" >> "$HOME/page"; {dashboard}')):
            (bin_ / name).write_text(f"#!/bin/sh\n{body}\n")
            (bin_ / name).chmod(0o755)
        # The job's own script, for real, over a stand-in for ~/.claude/lib that knows no state repo.
        for path in (".local/bin", ".claude/lib"):
            (self.home / path).mkdir(parents=True, exist_ok=True)
        commit = self.home / ".local/bin/dashboard-commit"
        if not commit.exists():
            commit.symlink_to(SCRIPT.parent / "dashboard-commit")
        (self.home / ".claude/lib/state.py").write_text("def state_repo():\n    return None\n")
        return self.jobs("run", "paced-run-complexity").returncode

    def test_the_page_is_written_after_every_paced_run_which_keeps_its_exit(self):
        for code, page in ((0, 0), (1, 0), (10, 0), (0, 1), (10, 1)):
            with self.subTest(code=code, page=page):
                (self.home / "page").unlink(missing_ok=True)
                self.assertEqual(self.paced_run(f"exit {code}", f"exit {page}"), code)
                self.assertEqual((self.home / "page").read_text(), "complexity\n")

    def test_a_timed_out_paced_run_still_ends_itself_and_gets_its_page(self):
        paced = """trap 'sleep 1; touch "$HOME/ended"; exit 10' TERM; sleep 30 & wait"""
        self.assertEqual(self.paced_run(paced, timeout="1s"), 124)
        self.assertTrue((self.home / "ended").exists(), "the run was killed before it could record its end")
        self.assertEqual((self.home / "page").read_text(), "complexity\n")

    def test_a_failed_commit_keeps_the_runs_exit_and_does_not_list_the_page_path(self):
        dashboard = 'echo "/x/README.md"; echo "page trouble" >&2'
        for code in (0, 10):
            with self.subTest(code=code):
                self.assertEqual(self.paced_run(f"exit {code}", dashboard), code)
        log = (self.home / ".local/state/jobs/paced-run-complexity.log").read_text()
        self.assertNotIn("/x/README.md", log)
        self.assertIn("page trouble\n", log)
        self.assertIn("dashboard-commit: no state repo", log)


class Status(Base):
    def test_status_flags_missing_block_failures_and_host_skips(self):
        r = self.jobs("status")
        self.assertEqual(r.returncode, 1)
        self.assertIn("missing", r.stdout)
        self.assertIn("skipped (host)", r.stdout)
        self.jobs("install")
        self.assertEqual(self.jobs("status").returncode, 0)
        self.write_list(LIST.replace("echo alpha", "exit 1"))
        self.jobs("run", "alpha")
        self.assertEqual(self.jobs("status").returncode, 1)

    def test_status_shows_needs_a_hand_apart_from_failure(self):
        self.jobs("install")
        self.write_list(LIST.replace("echo alpha", "echo 'proj: dirty-behind'; exit 10"))
        self.assertEqual(self.jobs("run", "alpha").returncode, 10)
        last = json.loads((self.home / ".local/state/jobs/alpha.last").read_text())
        self.assertEqual(last["exit"], 10)
        r = self.jobs("status")
        self.assertEqual(r.returncode, 1)
        row = next(l for l in r.stdout.splitlines() if l.startswith("alpha"))
        self.assertIn("10 (needs a hand)", row)
        self.write_list(LIST.replace("echo alpha", "exit 1"))
        self.jobs("run", "alpha")
        row = next(l for l in self.jobs("status").stdout.splitlines() if l.startswith("alpha"))
        self.assertNotIn("needs a hand", row)

    def test_status_flags_a_bad_line(self):
        self.jobs("install")
        self.write_list(LIST + "gamma 1x */5 * * * * true\n")
        r = self.jobs("status")
        self.assertEqual(r.returncode, 1)
        self.assertIn("gamma 1x", r.stdout)
        self.assertIn("alpha", r.stdout)

    def test_status_flags_stale_block(self):
        self.jobs("install")
        self.write_list(LIST.replace("*/5", "*/10"))
        r = self.jobs("status")
        self.assertEqual(r.returncode, 1)
        self.assertIn("stale", r.stdout)


if __name__ == "__main__":
    unittest.main()
