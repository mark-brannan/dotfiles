# Decisions

Rulings that are settled, newest first. One line each: the date, a short name,
the answer, and a link to where it was argued. A ruling here is the record —
the issue may close and the board card go away, but this line stays.

- 2026-12-12 — joplin-git-bridge alerting: one session-start line on conflict, failure or a stale run, because a dead bridge would stop note history unseen ([dotfiles#586](https://github.com/mark-brannan/dotfiles/pull/586)).
- 2026-12-10 — The churn guard: gone from claude and dotfiles, and the `churn-ok` label with it; the 2026-10-01 `churn-ok` line below no longer applies, because the guard stopped earning its place ([churn-guard removal](https://github.com/mark-brannan/claude/pull/568)).
- 2026-10-09 — A reversal is never Pencil: a default that contradicts an instruction — the linked issue, a design doc, a decisions line, a thread the user wrote — is a reversal, not the agent's to take however cheap the revert; the instruction stands and the thread stays open ([claude#127](https://github.com/mark-brannan/claude/issues/127), [claude#125](https://github.com/mark-brannan/claude/pull/125)).
- 2026-10-01 — `churn-ok`: the label is the user's alone, given on the PR; a request for it is never a card, a `human-ruling` item or an agora item. A working session may ask about the churn guard inline ([claude#10](https://github.com/mark-brannan/claude/pull/10)).
- 2026-10-01 — Sitting nag: never end a session for the user; it shapes a good stop ([#452](https://github.com/mark-brannan/dotfiles/pull/452)).
- 2026-10-01 — The private line, in pencil: privacy covers business strategy, closely held values and tone of voice; not the boat's name, MMSI or hostnames ([#464](https://github.com/mark-brannan/dotfiles/pull/464)).
- 2026-10-01 — Languette: plugin and copy denials made distinguishable; thresholds stay.
- 2026-10-01 — Archive on the *archivable* verdict alone ([#167](https://github.com/mark-brannan/dotfiles/issues/167)).
- 2026-10-01 — no-update-branch stays a deny ([#232](https://github.com/mark-brannan/dotfiles/pull/232)).
- 2026-09-27 — The last word is the user's ([#391](https://github.com/mark-brannan/dotfiles/pull/391)).
- 2026-09-25 — An issue is the exception, not the default; a repo's own rule overrides ([#373](https://github.com/mark-brannan/dotfiles/pull/373)).
- 2026-09-22 — Branch ownership: ownership of a PR branch is the live claim stamp on its card, not the branch's creator and not the age of the head. A runner may push to a branch carrying no live claim, always with `--force-with-lease`, and never merges; its commits carry an identifying trailer. ([branch ownership](https://github.com/mark-brannan/dotfiles/issues/206))
- 2026-09-23 — CI budget: the global CI-cost bullet stays issue-number-free. Root cause: colregs-engine conformance ([#337](https://github.com/mark-brannan/dotfiles/issues/337)); audit: [#340](https://github.com/mark-brannan/dotfiles/issues/340).
