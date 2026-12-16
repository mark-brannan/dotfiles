My dotfiles, managed with [yadm](https://yadm.io).

## Set up a machine

```
yadm clone git@github.com:mark-brannan/dotfiles.git
yadm bootstrap    # decrypts secrets; installs the cron jobs; keeps ~/CLAUDE.md out
dotsync           # the sync routine, from here on
```

That's it. `.config/yadm/bootstrap` also runs automatically right after
`yadm clone`.

Two things it needs that git can't give you:

* **The tools in [`deps.list`](.config/dotfiles/deps.list) on `PATH`.** A Mac
  is below; Linux, WSL and Pi are [RUNBOOK step 1](RUNBOOK.md#set-up-a-new-machine).
* **The machine's age key at `~/.config/sops/age/keys.txt`**, restored
  out-of-band from a password manager. It is never tracked here. Without it
  everything still installs — only the secrets stay ciphertext.

### A Mac, before the clone

`uname -m` picks the path: `arm64` is Apple Silicon and uses Homebrew;
`x86_64` is Intel and uses MacPorts. Never install both.

**Apple Silicon:**

```zsh
xcode-select --install
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
eval "$(/opt/homebrew/bin/brew shellenv)"   # this shell only
brew install yadm age sops jq gh flock coreutils bash tmux
brew install --cask claude-code
```

Ignore the installer's advice to add that `eval` to `~/.zprofile`. The
tracked `.zprofile` already does it, and a local copy collides with the clone.

**Intel:** run `xcode-select --install`, then the MacPorts `.pkg` for your
macOS from [macports.org](https://www.macports.org/install.php). In a new
terminal:

```zsh
sudo port install yadm age sops jq gh flock coreutils bash tmux
sudo port install claude-code    # needs macOS 13 or later
mkdir -p ~/.local/bin && ln -sf /opt/local/bin/bash ~/.local/bin/bash
```

The symlink matters: the tracked shell files put MacPorts last on `PATH`, so
without it macOS's bash 3.2 wins and the scripts that need bash 4 break.

**Then, on either:**

```zsh
command -v yadm age sops jq gh flock gtimeout claude   # eight paths
gh auth login            # GitHub.com, SSH, yes to a new key, log in with a browser
ssh -T git@github.com    # "Hi <user>! You've successfully authenticated"
mkdir -p ~/.config/sops/age && chmod 700 ~/.config/sops/age
pbpaste > ~/.config/sops/age/keys.txt   # copy the key from the password manager first
chmod 600 ~/.config/sops/age/keys.txt
age-keygen -y ~/.config/sops/age/keys.txt   # must print the recipient in .sops.yaml
```

A truncated paste fails that last check and nothing else: skip it and the
secrets just stay ciphertext.

### A Mac, after the clone

If `yadm clone` says local files "have been left unmodified", a file such as
the installer's `~/.zprofile` was there first. Keep anything you want from it,
then take the tracked copy:

```zsh
yadm status --short             # M marks each one
yadm checkout -- ~/.zprofile    # per file
```

Open a new terminal, then:

```zsh
~/.local/bin/dotfiles-deps                     # exit 0; "missing:" names what to install
bash -c 'mapfile -t x </dev/null' && echo ok   # bash 4+ first on PATH
ls ~/.config/secrets/                          # one .env per secrets/*.sops.env
dotfiles-claude-clone.sh move                  # ~/.claude becomes a clone of the claude repo
dotfiles-claude-clone.sh check                 # exit 0, "source: clone of", "hooks: ok"
claude                                         # log in, then quit
claude plugin list                             # languette@languette, enabled
```

If languette isn't listed: `claude plugin install languette@languette`.

After the next five-minute mark, `~/.local/bin/cron-jobs status` shows every
row exit 0. If `crontab` times out or is refused instead, give your terminal
and `/usr/sbin/cron` Full Disk Access (System Settings › Privacy & Security),
then run `~/.local/bin/cron-jobs install`.

`dotsync` (alias, defined in `.bashrc` and `.zsh_aliases`) is the whole
day-to-day routine:

```
yadm pull --rebase --autostash && yadm alt && yadm status --short
```

Every scheduled job is one line in `.config/jobs`; `bootstrap` installs them
with `.local/bin/cron-jobs` as one managed crontab block, the same on Linux,
WSL, Pis and Macs. One of them runs `.local/bin/dotfiles-sync.sh` every five
minutes. It brings dotfiles, the `~/.claude` clone and the languette plugin up
to date, only ever fast-forwards (and puts `~/.claude` back when `self-check`
fails after a pull), and re-installs the block, so a job added on
`main` reaches every machine by itself; see "Why the cron sync is the aliases,
plus one guard" below.

**Anything beyond this is in [RUNBOOK.md](RUNBOOK.md)** — sync, secrets, and
troubleshooting. Claude Code — hooks, rules, tools — lives in its own repo,
[mark-brannan/claude](https://github.com/mark-brannan/claude); after bootstrap,
`~/.local/bin/dotfiles-claude-clone.sh move` makes `~/.claude` a clone of it.
Its runbook is [RUNBOOK.md there](https://github.com/mark-brannan/claude/blob/main/RUNBOOK.md).

## Conventions that keep it quiet

* **Why the cron sync is the aliases, plus one guard.** `dotfiles-sync.sh`
  runs `pull --ff-only --autostash` on `$HOME`, `~/.claude` and the plugins
  we dogfood, the same command `claudesync` runs by hand. Unattended it needs
  one guard: when the autostash re-apply conflicts, git exits 0 and leaves the
  markers live, which on the boat left `settings.json` invalid and every hook
  denying. So a pull that ends with unmerged paths gets upstream's copy of
  those files checked out, the local edits stay in the stash, and the status
  line names them. A `skipped` in the status is the machine asking for a hand.

* **Memory exhaustion.** `earlyoom` (apt; `bootstrap` flags it missing) kills the
  largest process before the VM thrashes, as one did for seven hours on
  2026-11-17. WSL2: `swap=16GB` under `[wsl2]` in `C:\Users\<user>\.wslconfig`,
  untracked. `.local/bin/mem-sample` records memory every minute.
* **Machine-specific values are guarded or substituted, never hardcoded.** Use
  `$HOME`, `command -v foo`, `[ -d ... ]`, or `[[ "$OSTYPE" == darwin* ]]`. A file
  imported wholesale from another machine will spew errors on every other one.
* **Per-OS variants use yadm alternates**, e.g. `.gitconfig##os.Darwin` plus
  `.gitconfig##default`. Use `##default`, not `##os.Linux`: yadm reports the OS as
  `WSL` under WSL2, so an `os.Linux` alternate silently misses there. Never track
  the generated target (`.gitconfig`) as a real file too — yadm relinks it after
  every command and `yadm status` then shows a permanent `typechange`.
* **Credentials are never tracked.** `.gitignore` holds the never-sync list and
  `.config/yadm/hooks/pre_commit` enforces it at commit time, blocking both
  never-sync paths and secret-shaped values in added lines. Override a false
  positive with `YADM_ALLOW_SECRET=1 yadm commit`. Run `.local/bin/dotfiles-triage.sh`
  for a full inventory of `$HOME` against the same policy.
* **Secrets are sops+age, and plaintext never lands in the worktree.**
  Ciphertext sits tracked at `secrets/<name>.sops.env`; bootstrap decrypts each
  into `~/.config/secrets/<name>.env`, which is gitignored *and* outside the git
  worktree, so a later `yadm add` cannot sweep it up. Shells source
  `~/.config/secrets/*.env` at startup. A secret no shell should carry, like a
  signing key, lives in `secrets/on-demand/` instead: bootstrap never decrypts
  it, and the one script that needs it runs `sops -d` in memory.
  Uncommitted ciphertext reaches no other machine.
* **Some credentials stay outside sops**, made per machine or by logging in:

  | Credential | Where | How a machine gets one |
  |---|---|---|
  | The age key | `~/.config/sops/age/keys.txt` | restored by hand ([RUNBOOK](RUNBOOK.md)) |
  | SSH keys and host entries | `~/.ssh/id_*`, `~/.ssh/config` | made on the machine |
  | CLI logins (gh, interactive Claude, Codex, Gemini, Bitwarden, npm) | each tool's own file | the tool's login command |
  | Cloud and service keys outside the secrets list | wherever the tool keeps them | unsorted; `dotfiles-triage.sh` lists them |
* **Tool config that a tool rewrites lives outside git.** `~/.npmrc` is the case
  in point: npm overwrites it with an auth token on every login, so the settings
  live in `.profile`/`.zshenv` as `NPM_CONFIG_*` and the file itself is ignored.
  (A host that hasn't pulled since that change needs
  [a migration step](RUNBOOK.md#a-pull-refuses-local-changes-would-be-overwritten).)

## Shared git hooks

[`.githooks/dispatch`](.githooks/dispatch) gets every hook, runs the repo's
own, then the checks its `.githooks-checks` lists if
[`trusted-repos`](.config/githooks/trusted-repos) names its origin.

## Session continuity hooks

[`hooks/`](https://github.com/mark-brannan/claude/blob/main/hooks) in
mark-brannan/claude carries the machinery that makes one session pick up where
the last left off without being asked. State lives in the private
`claude_prompts_scratch` repo; `lib-state.sh` locates it and every hook
degrades to `~/.claude/state/global` if it isn't checked out.

| hook | event | what it does |
| --- | --- | --- |
| `session-start-seed-refresh.sh` | SessionStart | re-runs the cloud seed so a reused container tracks mark-brannan/claude, not the commit it was provisioned from |
| `session-start-continuity.sh` | SessionStart | injects the live `worklist --brief` (PRs ready, rulings pending, agent-ready issues, the agent's board), where the last three sessions left off, and the week's decision load |
| `stop-continuity.sh` | Stop | writes the session record, the decision log and an auto-checkpoint, then commits and pushes the state repo |
| `stop-sequence.py` | Stop | runs `stop-continuity.sh`, then `metrics-live.sh`'s 📦 notice, in that order, so the notice shows the verdict the checkpoint holds instead of computing a second one |
| `measure-git-events.sh` | PostToolUse | logs branches created, PRs opened, cherry-picks |
| `no-persistent-polling.sh` | PreToolUse | denies wakeups bound to a live session, which re-send its whole context on every fire |

Two design rules, both scars:

* **Nothing depends on the assistant emitting a marker.** The predecessor,
  `log-decisions.sh`, parsed a `⛁ … gate:` line it was supposed to write
  and cited a "Gates" section of `CLAUDE.md` that never existed. It logged
  zero lines. Everything is now derived from the transcript JSONL and from
  git, both of which the harness writes whether or not anyone remembers to.
* **One state file per session, never a shared append-only log.** Parallel
  sessions are normal here; per-session paths mean two of them never write
  the same file and so never conflict on push. The Stop hook still takes a
  `flock` before rebasing, because they do share a worktree.

A third scar, added 2026-08-19: **a fresh cloud clone has no git filters
wired.** The clean/smudge programs (sops among them) are not on `PATH`, so a
`git add` through a declared-but-unconfigured filter commits mangled content
and the damage only shows up later. `stop-continuity.sh` checks
`.gitattributes` against `git config filter.<name>.clean` before staging and
refuses, recording the refusal in the checkpoint rather than skipping quietly.

`session-metrics.jq` types each question put to the user by what it cost her:
`scoping` (before any file was written — cheap), `inline` (a bounded choice
that blocks the current task), `gate` (open-ended, mid-flight, needs her to
reload context the session accumulated and she didn't).

## The prose-budget engine

The engine is [`bin/prose-budget`](https://github.com/mark-brannan/claude/blob/main/bin/prose-budget) in mark-brannan/claude;
its rules, its config format and how it guards its own config against
weakening are documented there, in its header and in
[RUNBOOK.md § Check a repo's prose budgets](https://github.com/mark-brannan/claude/blob/main/RUNBOOK.md#check-a-repos-prose-budgets).
This repository keeps only what is its own: [`docs/budgets.json`](docs/budgets.json),
the `prose-budget` job in `ci.yml`, which calls the reusable workflow in
`mark-brannan/.github` (that fetches the engine from mark-brannan/claude
`main`, unpinned on purpose). The guard that denies a `git commit` on
findings, `prose-budget-commit`, ships in the languette plugin.

## Ephemeral cloud sessions

Claude Code cloud sessions run as root on a throwaway Ubuntu VM with no
`~/.claude/settings.json`. **Project settings still load** when the repo is a
session source — confirmed 2026-08-19, a symphony `PreToolUse` hook fired in a
cloud session with no user-scope settings at all — so a repo carrying its own
`.claude/settings.json` already closes the gap for itself.

What the seed script buys is the *other* repos: standing orders, `rules/` and
the hooks in a session working on something that has no `.claude/` of its own,
plus `deniedMcpServers` at user scope. The script is
[`bin/cloud-session-setup.sh`](https://github.com/mark-brannan/claude/blob/main/bin/cloud-session-setup.sh)
in mark-brannan/claude; what it installs and how is documented there, not here.

**The procedure — the setup-script blob, the two sources, and how to verify —
is [RUNBOOK.md § Create a cloud environment](https://github.com/mark-brannan/claude/blob/main/RUNBOOK.md#create-a-cloud-environment)
in that repo.** What follows is what this repo owns: why a cloud VM does not
get its `$HOME` from here.

**Deliberately not yadm**, even though yadm manages everything else here:

* Nothing in this repo uses yadm's own encryption — secrets are sops+age, and
  the age key is never tracked, so it cannot reach a VM. There is no encrypted
  content for yadm to handle.
* The only alternate is `.gitconfig`, and installing it there is actively
  harmful: `yadm clone` replaces the VM's `.gitconfig` with a symlink to
  `.gitconfig##default`, wiping the session's own git identity, commit signing
  and proxy auth, and pointing `credential.helper` at a `gh` that isn't
  installed.
* `yadm clone` also prompts on `/dev/tty` to run the bootstrap, which would
  hang the setup window.

## Archive

`archive/` holds content carried over from the old chezmoi layout that isn't checked out
live into `$HOME` on any current machine — SignalK Pi plugin config (superseded by the
`signalk/` config tracked in the boat's own maintenance repo) and Mac-specific
`platformio` symlink targets. Preserved for reference, not deleted.

Refs and inspiration:
* https://yadm.io/docs/getting_started
* https://scottspence.com/posts/my-updated-zsh-config-2025
* https://dotfiles.github.io/inspiration/
* https://www.daytona.io/dotfiles/ultimate-guide-to-dotfiles
* https://thevaluable.dev/zsh-completion-guide-examples/
