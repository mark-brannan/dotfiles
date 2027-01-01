# Agent decisions

Append-only. Each entry is a call an agent made in pencil: a default it took
under the one-way-door test, with its undo. Written by `agent-decision`; the
heading is the UTC stamp, so `agent_decisions.md#<stamp>` links one entry.

### 20261104t060704z
- Workshop setup in bootstrap only warns on failure, never fails bootstrap Undo: move or drop the workshop block in .config/yadm/bootstrap ([#585](https://github.com/mark-brannan/dotfiles/pull/585))

### 20261112t042442z
- hook scripts sit in .githooks/checks/, leaving the top of .githooks/ for git's event names Undo: move the files up one level ([#590](https://github.com/mark-brannan/dotfiles/pull/590))

### 20261112t042445z
- a Dependabot entry watches the gitleaks pin under .githooks/docker/gitleaks Undo: delete the docker entry in .github/dependabot.yml ([#590](https://github.com/mark-brannan/dotfiles/pull/590))

### 20261112t043241z
- the gitleaks finding on a test fixture is answered with a scoped allowlist entry Undo: drop the allowlist entry and change the fixture string ([#590](https://github.com/mark-brannan/dotfiles/pull/590))

### 20261118t223007z
- Per-repo opt-in file is .githooks-checks at the repo root: one check name per line, # comments, stage implied by the check; unknown name blocks Undo: rename the file in dispatch and both consumers ([#597](https://github.com/mark-brannan/dotfiles/pull/597))

### 20261118t223012z
- Global core.hooksPath wiring lives in the tracked .gitconfig##default and ##os.Darwin, not a git config --global line in bootstrap Undo: move the [core] hooksPath lines into bootstrap as git config --global ([#597](https://github.com/mark-brannan/dotfiles/pull/597))

### 20261118t223016z
- Dispatcher passes through 25 hook names; push-to-checkout, proc-receive and fsmonitor-watchman left out because their presence changes git behaviour; all opted checks run even after one fails Undo: add or remove a hook-name link ([#597](https://github.com/mark-brannan/dotfiles/pull/597))

### 20261118t223335z
- Opt-in honoured only when the repo's origin host/owner/name is in tracked ~/.config/githooks/trusted-repos (exact, case-insensitive, no wildcards) Undo: swap the trusted-repos check in dispatch for a per-clone git config key ([#597](https://github.com/mark-brannan/dotfiles/pull/597))

### 20261204t115341z
- dotfiles-sync rollback trigger narrowed: self-check --offline with no session id, two failing runs, exits 1-3 only, clone on main only; other exits named, not rolled back Undo: widen the case / drop flags and retry in dotfiles-sync.sh ([#599](https://github.com/mark-brannan/dotfiles/pull/599))

### 20261210t010411z
- clone-ff: updated is not needs-a-hand; its lines print only on an exit-0 run Undo: count updated as needs-a-hand in clone-ff FINE set and print its lines always ([#602](https://github.com/mark-brannan/dotfiles/pull/602))

### 20261210t010414z
- joplin-git-bridge: a busy repo (synced, not committed) counts as needs-a-hand beside open conflicts Undo: drop needs_a_hand from the repo_busy branch in joplin-git-bridge ([#602](https://github.com/mark-brannan/dotfiles/pull/602))

### 20261210t010418z
- joplin-git-bridge: INFO lines held to run end and dropped on an exit-10 run Undo: print INFO lines to stderr or at once instead of holding them ([#602](https://github.com/mark-brannan/dotfiles/pull/602))

### 20261210t013230z
- clone-ff: missing and not-a-clone are not needs-a-hand states; an absent clone is configuration Undo: drop missing/not-a-clone from FINE in clone-ff ([#602](https://github.com/mark-brannan/dotfiles/pull/602))

### 20261216t195701z
- cron-jobs crontab timeout defaults to 30 s Undo: set CRON_JOBS_CRONTAB_TIMEOUT or change the default in cron-jobs ([#612](https://github.com/mark-brannan/dotfiles/pull/612))

### 20261216t202046z
- dotfiles tracks ~/.ssh/config alone; keys, known_hosts and config.local stay ignored Undo: restore .ssh/ in .gitignore ([#614](https://github.com/mark-brannan/dotfiles/pull/614))

### 20261216t205908z
- RUNBOOK install lines spelled out, matched to deps.list by test, not curl|awk ([#617](https://github.com/mark-brannan/dotfiles/pull/617))

### 20261216t205932z
- Intel Mac via MacPorts per the review thread; bash 5 via a link in ~/.local/bin; held until run on that Mac Said: https://github.com/mark-brannan/dotfiles/pull/607#discussion_r4952727291 ([#617](https://github.com/mark-brannan/dotfiles/pull/617))

### 20261216t213644z
- Tool files land off main with RUNBOOK checks conditional, instead of reverting the #607 merge on #617 Undo: drop the if once dotfiles#617 is on main ([#618](https://github.com/mark-brannan/dotfiles/pull/618))

### 20261216t215539z
- credential-health: any non-2xx or no response counts as failed credential-health: daily at 07:10 on every host credential-health: the Discord webhook is probed with a GET ([#619](https://github.com/mark-brannan/dotfiles/pull/619))

### 20261216t224536z
- credential-health decrypts on-demand secrets too, as A was built on claude#637 Undo: skip on-demand paths in undecryptable() ([#620](https://github.com/mark-brannan/dotfiles/pull/620))

### 20261216t224541z
- sops missing on a host with decrypted secrets fails every row Undo: make OSError a skip ([#620](https://github.com/mark-brannan/dotfiles/pull/620))

### 20261216t224546z
- SOPS_AGE_KEY_FILE defaults to ~/.config/sops/age/keys.txt under cron Undo: drop the setdefault ([#620](https://github.com/mark-brannan/dotfiles/pull/620))

### 20261220t052710z
- prt-requests runs every two hours, not hourly: half the API cost Undo: change the cron field ([#630](https://github.com/mark-brannan/dotfiles/pull/630))

### 20261230t105610z
- dotfile drift report: 15 min grace; .bash_logout, .zlogout and .bash_aliases not reported ([#651](https://github.com/mark-brannan/dotfiles/pull/651))

### 20261230t105821z
- elan PATH entry not mirrored to .zshenv Undo: add the same guarded block to .zshenv ([#650](https://github.com/mark-brannan/dotfiles/pull/650))

### 20261231t091553z
- Two test jobs, so each uploads raw data and a small `coverage-xml` job merges it; no test runs twice. ([#656](https://github.com/mark-brannan/dotfiles/pull/656))

### 20261231t091556z
- `tool-tests` and `githooks-tests` now set up Python 3.12 (the runner's system version) to install `coverage`. ([#656](https://github.com/mark-brannan/dotfiles/pull/656))

### 20261231t091600z
- Settings live in `.github/coveragerc`, not at the root, which is `$HOME`. ([#656](https://github.com/mark-brannan/dotfiles/pull/656))

### 20261231t224730z
- paced-run-complexity: a failed page after a clean run leaves the job at exit 0, as the card brief asks, over the review's no-message-without-a-reader point Undo: page=$?; [ "$rc" -ne 0 ] && exit $rc; exit $page ([#657](https://github.com/mark-brannan/dotfiles/pull/657#discussion_r5113267454)) ([#657](https://github.com/mark-brannan/dotfiles/pull/657))

### 20270101t114727z
- backlog-label runs at 07:20 daily, on one host, with a 12-minute limit Undo: edit the line in .config/jobs ([#661](https://github.com/mark-brannan/dotfiles/pull/661))

### 20270101t143756z
- CodeRabbit config: added only inheritance: true; left the keys that repeat the shared config in place ([#662](https://github.com/mark-brannan/dotfiles/pull/662))
