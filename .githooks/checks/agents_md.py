#!/usr/bin/env python3
"""Pre-commit: project instructions live in AGENTS.md; CLAUDE.md only imports them.

Judges the index, not the working tree, and only in a repo whose origin is
github.com/mark-brannan/*. A repo with neither file passes. The same rule as
.github/scripts/agents-md.sh in mark-brannan/.github, which CI runs.

Called by ../dispatch, and by the hook of a repo that sets its own
core.hooksPath and so never reaches dispatch.
"""
import re
import subprocess
import sys

ORIGIN = re.compile(r"(?:[a-z+]+://)?(?:[^@/]*@)?github\.com[:/]mark-brannan/([^/]+?)(?:\.git)?/*", re.I)


def git(*args):
    return subprocess.run(("git",) + args, capture_output=True)


def staged(path):
    """The staged text of path, or None when the index has no such file."""
    r = git("cat-file", "blob", ":" + path)
    return r.stdout.decode(errors="replace") if r.returncode == 0 else None


def main():
    origin = ORIGIN.fullmatch(git("config", "--get", "remote.origin.url").stdout.decode().strip())
    if not origin:
        return 0

    # mark-brannan/claude ships its root CLAUDE.md as the user-level file.
    files = [("CLAUDE.md", "@AGENTS.md")] if origin[1].lower() != "claude" else []
    files.append((".claude/CLAUDE.md", "@../AGENTS.md"))

    agents = staged("AGENTS.md") is not None
    errors, imports = [], False
    for path, line in files:
        text = staged(path)
        if text is None:
            continue
        imports = True
        if not agents:
            errors.append(f"{path}: project instructions live in AGENTS.md: move this file's "
                          f"content there and leave only the line {line} here")
        elif text.replace("\r", "").rstrip("\n") != line:
            errors.append(f"{path}: must be only the line {line}; move anything else to AGENTS.md")
    if agents and not imports:
        errors.append("AGENTS.md: Claude Code needs a CLAUDE.md beside this file "
                      "holding only the line @AGENTS.md")

    for e in errors:
        print("githooks: " + e, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
