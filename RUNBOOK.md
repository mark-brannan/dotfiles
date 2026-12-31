# Dotfiles runbook

Procedures for the machines these dotfiles live on. Getting started and the
*why* are in [README.md](README.md); Claude Code's hooks, cloud environments and
PR workflows are in [mark-brannan/claude's RUNBOOK.md](https://github.com/mark-brannan/claude/blob/main/RUNBOOK.md).

**Deliberately partial.** Only procedures that have been run are written down.
Age-key rotation and the two incident responses — a secret committed in
plaintext, a lost key — are known gaps; a guessed procedure is worse than none.

## Where things are

**Machines**
- [Set up a new machine](#set-up-a-new-machine)
- [Set up a Mac](#set-up-a-mac)
- [Machine dependencies by layer](#machine-dependencies-by-layer)
- [Compare bash and zsh on a machine](#compare-bash-and-zsh-on-a-machine)
- [Prune old local branches](#prune-old-local-branches)
- [Move ~/.claude to its own clone](#move-claude-to-its-own-clone)
- [Check ~/.claude](#check-claude)
- [Roll ~/.claude back to yadm](#roll-claude-back-to-yadm)

**Secrets**
- [Add a secret](#add-a-secret)
- [Rotate a secret](#rotate-a-secret)
- [Clear a pre-commit false positive](#clear-a-pre-commit-false-positive)

**Troubleshooting**
- [`yadm status` shows a permanent typechange](#yadm-status-shows-a-permanent-typechange)
- [A pull refuses: local changes would be overwritten](#a-pull-refuses-local-changes-would-be-overwritten)
- [dotsync aborts: untracked files would be overwritten](#dotsync-aborts-untracked-files-would-be-overwritten)
- [Needs a hand: `dotfile drift:`](#needs-a-hand-dotfile-drift)
- [Nothing decrypts on a new machine](#nothing-decrypts-on-a-new-machine)
- [A dev server in WSL2 is unreachable from any other device](#a-dev-server-in-wsl2-is-unreachable-from-any-other-device)

---

## Set up a new machine

**1 — Tooling.** [.config/dotfiles/deps.list](.config/dotfiles/deps.list) is
what each platform needs. `tmux` is optional. Mac: [Set up a Mac](#set-up-a-mac).

```bash
sudo apt-get update && sudo apt-get install -y yadm age jq gh curl util-linux coreutils shfmt nodejs tmux earlyoom
```

sops has no apt package; install the checksummed release binary (amd64 or
arm64 — 32-bit Pi OS has no build):

```bash
cd "$(mktemp -d)"
V=$(curl -fsSL https://api.github.com/repos/getsops/sops/releases/latest | jq -r .tag_name)
B="sops-$V.linux.$(dpkg --print-architecture)"
curl -fsSLO "https://github.com/getsops/sops/releases/download/$V/$B"
curl -fsSLO "https://github.com/getsops/sops/releases/download/$V/sops-$V.checksums.txt"
sha256sum --check --ignore-missing "sops-$V.checksums.txt"   # must print: <binary>: OK
sudo install -m 0755 "$B" /usr/local/bin/sops
```

uv has no apt package; the bootstrap's workshop `setup.sh` stops without it, and the
workshop andon cord runs `uv run`. Install it onto the PATH that cron and non-interactive
ssh see (`/usr/local/bin`, not only `~/.local/bin`):

```bash
cd "$(mktemp -d)"
T="uv-$(uname -m)-unknown-linux-gnu.tar.gz"
curl -fsSLO "https://github.com/astral-sh/uv/releases/latest/download/$T"
curl -fsSLO "https://github.com/astral-sh/uv/releases/latest/download/$T.sha256"
sha256sum --check "$T.sha256"   # must print: <tarball>: OK
tar xzf "$T" && sudo install -m 0755 "${T%.tar.gz}/uv" "${T%.tar.gz}/uvx" /usr/local/bin/
env -i PATH=/usr/local/bin:/usr/bin:/bin sh -c 'command -v uv'   # /usr/local/bin/uv
command -v yadm age sops jq gh flock timeout uv shfmt node   # all ten, before continuing
```

Claude Code on Linux comes from Anthropic's signed apt repo; check the key:

```bash
sudo apt update && sudo apt install -y curl gnupg
sudo install -d -m 0755 /etc/apt/keyrings
sudo curl -fsSL https://downloads.claude.ai/keys/claude-code.asc -o /etc/apt/keyrings/claude-code.asc
gpg --show-keys /etc/apt/keyrings/claude-code.asc   # must be 31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE
echo "deb [signed-by=/etc/apt/keyrings/claude-code.asc] https://downloads.claude.ai/claude-code/apt/stable stable main" | sudo tee /etc/apt/sources.list.d/claude-code.list
sudo apt update
sudo apt install -y claude-code
claude --version                    # prints a version number
```

**2 — The age key, before the clone.** Restore it from the password manager; it is
never in git. Without it the bootstrap runs but decrypts nothing.

```bash
mkdir -p ~/.config/sops/age && chmod 700 ~/.config/sops/age
# paste the key in:
$EDITOR ~/.config/sops/age/keys.txt
chmod 600 ~/.config/sops/age/keys.txt
```

A truncated paste is the realistic failure and is otherwise invisible:

```bash
age-keygen -y ~/.config/sops/age/keys.txt   # must print the recipient in .sops.yaml
```

**3 — Clone.** `yadm clone` prompts on the terminal to run the bootstrap; say
yes, or run it yourself after.

```bash
yadm clone git@github.com:mark-brannan/dotfiles.git
yadm bootstrap      # idempotent; safe to re-run at any time
```

**4 — Verify.** The bootstrap prints `==> bootstrap done`. Then:

```bash
~/.local/bin/dotfiles-deps                  # exit 0; "missing:" names what to install (step 1; oh-my-zsh: the zsh step in "Set up a Mac"). 32-bit Pi OS: sops stays missing
ls -l ~/.config/secrets/          # one .env per tracked secrets/*.sops.env
yadm status --short               # expect clean, or only files you know about
sh ~/.local/bin/dotfiles-triage.sh | head -40   # read-only inventory vs policy
```

**5 — Stay in sync.** `dotsync` is an alias:

```bash
dotsync    # alias: yadm pull --rebase --autostash && yadm alt && yadm status --short
```

Run `yadm alt` by hand after editing any `##`-suffixed file; a stale alternate
symlink looks exactly like a working one.

Unattended, cron runs every job in `~/.config/jobs`, the five-minute
fast-forward-only sync among them. `yadm bootstrap` installs them; on a
machine that predates it:

```bash
~/.local/bin/cron-jobs install
```

Verify, after the next five-minute mark:

```bash
~/.local/bin/cron-jobs status            # every row exit 0; "crontab block: current"
~/.local/bin/dotfiles-sync.sh --status   # one line, timestamped within 5 min
```

`skipped:` names what to fix; a job's output is in `~/.local/state/jobs/<name>.log`.
No runs at all: on WSL, `systemctl is-active cron`.

## Set up a Mac

`uname -m`: `arm64` uses Homebrew, `x86_64` MacPorts, because Homebrew may not work properly on Intel. Both may be installed.

**Apple Silicon:**

```zsh
xcode-select --install
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
eval "$(/opt/homebrew/bin/brew shellenv)"   # this shell only: stay in it until the clone
brew install yadm age sops jq gh flock coreutils bash uv shfmt node tmux
brew install --cask claude-code
```

Skip the installer's `~/.zprofile` advice: it collides with the tracked file.

**Intel:** `xcode-select --install`, the [MacPorts](https://www.macports.org/install.php) `.pkg`, a new terminal:

```zsh
sudo port install yadm age sops jq gh flock coreutils bash uv shfmt tmux
sudo port install nodejs22       # MacPorts versions its Node port
sudo port install claude-code    # macOS 13+
mkdir -p ~/.local/bin && ln -sf /opt/local/bin/bash ~/.local/bin/bash
```

The symlink puts bash 5 ahead of macOS's 3.2.

**Either:**

```zsh
command -v yadm age sops jq gh flock gtimeout uv shfmt node claude   # eleven paths
gh auth login            # SSH; let it make a key
ssh -T git@github.com    # "Hi <user>!"
```

Then [steps 2–3](#set-up-a-new-machine). If `yadm clone` left files "unmodified":

```zsh
yadm status --short             # M: each one
yadm checkout -- ~/.zprofile    # per file
```

New terminal; step 4, [the ~/.claude move](#move-claude-to-its-own-clone), then:

```zsh
bash -c 'mapfile -t x </dev/null' && echo ok   # bash 4+ first on PATH
claude                                         # log in, then quit
claude plugin list                             # languette@languette, enabled
```

Bootstrap clones what `.zshrc` loads: oh-my-zsh, spaceship and four plugins. A Mac
cloned before that landed, after `dotsync`:

```zsh
~/.local/bin/dotfiles-zsh-setup.sh   # never the oh-my-zsh installer: it replaces ~/.zshrc
zsh -lic true                        # prints nothing; "not found" names a gap
```

Boxes in the prompt: a Nerd Font as the terminal's font. Apple Silicon: `brew install --cask font-meslo-lg-nerd-font`.
Intel: [Meslo from nerdfonts.com](https://www.nerdfonts.com/font-downloads), open each `.ttf`, Install.

No languette: `claude plugin install languette@languette`. A hung `crontab`: give the
terminal and `/usr/sbin/cron` Full Disk Access, then `cron-jobs install`.

## Machine dependencies by layer

Beyond [deps.list](.config/dotfiles/deps.list), which `dotfiles-deps` checks.
Evidence is what each repo's code invokes (checked 2026-12-16). Per-machine means
only where that repo is deployed; a guess is marked.

- **Claude layer** (mark-brannan/claude), every machine: `python3` (hooks, `bin/`), `git`, `gh`, `jq`, `timeout` (`gtimeout` on a Mac), `flock`, `ssh`, `curl`.
- **languette** (plugin): `python3` 3.9+, standard library only. `shfmt` is the shell parser it trusts; languette calls it optional, here it is required.
- **Workshop** (mark-brannan/workshop): the bootstrap clones it on every box and runs its `setup.sh`, which needs `uv` and installs or names the rest (OpenSCAD, OrcaSlicer, ffmpeg and so on). The list is its [README "New box"](https://github.com/mark-brannan/workshop/blob/main/README.md#new-box).
- **Home-automation** (mark-brannan/home-automation), per machine, the box that runs the bridge: `python3`, `sops` + `age` (its `*.sops.yaml` secrets). `docker` and `esphome` for the ESPHome work only.
- **space-weather** (jobs on NucBoxK12 only): `node` at `/usr/bin/node`, as `~/.config/jobs` hard-codes. `node` is required everywhere (workshop's support-fins, `npm-publish-bg`).
- **Reaching NucBoxK12**: `tailscale` (the box has no resolvable `.local` name from a Mac) and `ssh`. `tailscale` is an app on a Mac; not in deps.list.
- **Andon cords**: see the andon cord section of mark-brannan/claude's RUNBOOK. Each cord is a per-machine symlink into `~/.config/andon/cords/`, made by hand; nothing checks that it exists or can run.

## Compare bash and zsh on a machine

PATH and exported variables go in `~/.profile`, in POSIX sh; `.zprofile` and
`.zshenv` only load it. After changing it, and on a Mac after an installer has run:

```bash
~/.local/bin/shell-parity; echo $?   # prints only 0; 2 and a message: no zsh on this box, nothing compared
```

Lines above the number name what one shell finds and the other does not. An
installer that added its own line to `.zprofile`: put the directory in `~/.profile`
instead, then `yadm checkout -- ~/.zprofile`, and run the command again.

Differences that stay:

| | Mac | Linux, WSL |
|---|---|---|
| Login shell (`echo $SHELL`) | zsh: `$x` is one word; a wildcard with no match is an error | bash: `$x` splits; an unmatched wildcard is passed as typed |
| `sed -i`, `date -d`, `stat -c` | BSD tools: other flags | GNU |
| `timeout` | `gtimeout` is the one always there | `timeout` |
| Plain `ssh host cmd` | full PATH, from `.zshenv` | the system PATH only |

## Prune old local branches

```bash
prune-branches           # preview
prune-branches --delete
```

Verify: exit 0 and a final `deleted N branch(es)` line; each deletion line
carries its undo. `prune-branches --help` has the rules.

## Move ~/.claude to its own clone

Run once per machine after the dotfiles PR that stops tracking `.claude/` has
merged, or on a new machine after [step 3](#set-up-a-new-machine). The PR
deletes every file yadm put in `~/.claude` on each machine it reaches, clone or
no clone, within five minutes (cron), `settings.json` included: until this
runs, a new Claude Code session there starts with no hooks, permissions or
denied connectors. Safe to re-run; it never pushes.

```sh
dotfiles-claude-clone.sh move
```

Verify: `dotfiles-claude-clone.sh check` exits 0 with `source: clone of
...claude.git` and `hooks: ok`. A non-zero local-change count is uncommitted
edits in `~/.claude`. Undo: [roll back](#roll-claude-back-to-yadm). Before an
SSH key is set up: `CLAUDE_REPO=https://github.com/mark-brannan/claude.git`.

## Check ~/.claude

```sh
dotfiles-claude-clone.sh check
```

Verify: exit 0. `source: yadm` means yadm still delivers it (not moved, or
rolled back). `FAIL: missing ...` means Claude Code on this machine is
missing its settings or hooks: run the move again, or roll back.

## Roll ~/.claude back to yadm

**Once, on github.com:** open the dotfiles PR that stopped tracking `.claude/`
(the command prints its commit, which links the PR), press **Revert**, merge.
**On every machine,** before or after that:

```sh
dotfiles-claude-clone.sh rollback
```

It moves the clone's history to `~/claude-snapshot-<time>/dot-git` (undo: `mv`
it back) and restores `.claude/` from dotfiles; `yadm status` shows it as added
(`A`) until the revert arrives. A machine still holding the clone refuses the
revert's pull until this runs.

Verify: `dotfiles-claude-clone.sh check` exits 0 with `source: yadm` and
`hooks: ok`. Delete `~/claude-snapshot-*` once it does.

## Add a secret

```bash
dotfiles-add-secret.sh <name>
```

`<name>` is the only thing you choose. The script opens `$EDITOR` on the new
file — write `KEY=value` lines, one per line, no `export`, no quotes unless
the value contains spaces — then encrypts it in place at
`~/secrets/<name>.sops.env`, asks before committing, and runs the bootstrap.
`--no-commit` stops short of the `yadm commit`.

*Verify:* it prints `==> encrypted ...` and `==> decrypted to ... (N value(s))`
with N matching the lines you wrote. Anything else is a failure and it exits
non-zero.

The value only reaches shells started after the bootstrap:

```bash
exec $SHELL -l
```

On every other machine: `dotsync && yadm bootstrap`, then a fresh shell.

**If the script isn't there** (a cloud session, a box mid-bootstrap), the same
five steps by hand. Write the plaintext at its final path — `.sops.yaml` only
matches `secrets/` and the `.sops.<ext>` suffix, so encrypting from `/tmp`
fails with `no matching creation rules found`:

```bash
NAME=example
$EDITOR ~/secrets/$NAME.sops.env
sops -e -i ~/secrets/$NAME.sops.env
head -3 ~/secrets/$NAME.sops.env    # every value must read KEY=ENC[AES256_GCM,...]
yadm add ~/secrets/$NAME.sops.env && yadm commit -m "secrets: add $NAME" && yadm bootstrap
```

**Exception — a secret you do not want in every process.** The startup loop
exports into every shell and everything it spawns. `claude-token.env` is
excluded from that loop by name and sourced only inside the `claude` wrapper
function (see `.zshrc`), and only where `~/.claude` holds no saved login. A new
secret needing the same treatment gets its basename added to the `case` in both
`.zshrc` and `.bashrc` and its own wrapper; the script does not do this for you.

**Exception — a secret no shell should carry**, like a signing key. Put it in
`~/secrets/on-demand/` and have the script that uses it run `sops -d` itself;
bootstrap never decrypts that directory:

```bash
$EDITOR ~/secrets/on-demand/$NAME.sops.env
sops -e -i ~/secrets/on-demand/$NAME.sops.env
yadm bootstrap && ls ~/.config/secrets/$NAME.env    # must say: No such file
```

## Rotate a secret

```bash
sops ~/secrets/<name>.sops.env    # decrypts to $EDITOR, re-encrypts on save
yadm diff ~/secrets/<name>.sops.env   # ciphertext changed; plaintext never shown
yadm commit -m "secrets: rotate <name>"
```

Then on every other machine: `dotsync && yadm bootstrap`, and restart shells so
the new value is sourced.

*Verify:* the restarted shell has the new value, not the old one:

```bash
printenv <KEY>    # must match what you just wrote into ~/secrets/<name>.sops.env
```

A stale value means the shell wasn't actually restarted, or bootstrap didn't
run — fix that first. Revoke the old credential at the provider *after* the
new one is confirmed working, not before.

## Clear a pre-commit false positive

`~/.config/yadm/hooks/pre_commit` **fails closed**: an abort naming no path
means it could not read the commit (`YADM_HOOK_REPO`/`WORK` unset — yadm older
than 3.2), not that it found something. Upgrade yadm rather than override.

```bash
yadm commit -m "..."                       # read exactly which path/line it named
# confirm it really is a false positive, then:
YADM_ALLOW_SECRET=1 yadm commit -m "..."
```

If the same path trips it repeatedly, fix the policy rather than the commit:
`.gitignore`, the `NEVER` class in `.local/bin/dotfiles-triage.sh`, and the
`pre_commit` hook mirror each other and should be edited together.

## `yadm status` shows a permanent typechange

```bash
yadm rm --cached .gitconfig        # stop tracking the generated target
grep -n '^\.gitconfig$' ~/.gitignore || echo '.gitconfig' >> ~/.gitignore
yadm alt && yadm status --short    # clean
```

## A pull refuses: local changes would be overwritten

Almost always a file that used to be tracked and now isn't — `.npmrc` is the
known case. Save it, drop the local copy, pull, restore.

```bash
cp ~/<file> /tmp/<file>.bak
yadm checkout -- <file>
dotsync
cp /tmp/<file>.bak ~/<file>
```

Verify: `diff /tmp/<file>.bak ~/<file>` — no output means the restore matched
exactly; any diff means the copy silently failed and `~/<file>` is still wrong.

If it is not a de-tracked file, `yadm status --short` and `yadm diff <file>`
first — do not blanket-checkout a file you have not read.

## dotsync aborts: untracked files would be overwritten

**Symptom.** `dotsync` stops with (a plain merge says "by merge"):

```
error: The following untracked working tree files would be overwritten by checkout:
        .local/bin/some-script.sh
Please move or remove them before you switch branches.
Aborting
```

**Cause.** The file exists in `$HOME` untracked and the commit being pulled
adds it: typically an earlier session copied an unmerged PR's files into
`$HOME` by hand, and the PR then merged. Git aborts before changing anything.
The cron `dotfiles-sync.sh` hits the same refusal and logs `skipped: ...
fast-forward refused by dirty files` to syslog (tag `dotfiles-sync`).

**Recovery.** Never `rm` first: a copy that differs from the merged version may
be work that exists nowhere else.

```bash
yadm fetch
yadm status | head -3        # a rebase in progress? resolve that first
work=$(mktemp -d)
# list the blockers from the pull's own error (yadm status hides untracked
# files); when nothing blocks, this is a real pull
yadm pull --rebase --autostash 2>&1 | grep -P '^\t' | tr -d '\t' > "$work/blockers"
(cd ~ && tar cf "$work/untracked.tar" -T "$work/blockers")   # snapshot, outside $HOME
while read -r f; do
  yadm show "@{u}:$f" | diff -q - ~/"$f" >/dev/null && echo "same     $f" || echo "DIFFERS  $f"
done < "$work/blockers"
```

- `same`: your copy is what the PR merged; `rm ~/<file>`.
- `DIFFERS`: read `yadm show "@{u}:<file>" | diff - ~/<file>`. Keep a change
  worth keeping out of the delete (the snapshot holds it) and re-apply it on
  top of the pulled file afterwards. Do not delete on a guess.

Then `dotsync`; verify with `yadm status --short` and `yadm diff @{u} --stat`,
both silent. Keep `$work/untracked.tar` for a day: it is the only copy of
anything you chose not to restore.

## Needs a hand: `dotfile drift:`

`dotfile drift:` names a file that changed in `$HOME` outside a commit; nothing
was reverted. Read it (`yadm diff HEAD -- FILE`, or `cat` an untracked one), then
keep it through a PR, or undo it: `yadm checkout HEAD -- FILE`, or move an
untracked file aside.

Verify: `~/.local/bin/dotfiles-sync.sh; echo $?` prints `0` and no
`dotfile drift:` line. Kept through a PR: the same check, run after the PR has
merged and the next sync has run.

## Nothing decrypts on a new machine

```bash
command -v sops age                              # both must exist
age-keygen -y ~/.config/sops/age/keys.txt        # must match .sops.yaml's recipient
sops -d ~/secrets/<name>.sops.env | head -1      # the actual failure message
```

A key that does not match the recipient in `.sops.yaml` cannot decrypt anything
and never will — it is not a permissions problem. Restore the correct key from
the password manager, or re-encrypt from a machine that still holds the old one.

## A dev server in WSL2 is unreachable from any other device

Nothing is wrong with the server. Under mirrored networking WSL shares the
Windows network namespace, so Windows Firewall governs its inbound traffic and
blocks it by default. Open the ports once, on Windows.

`New-NetFirewallHyperVRule` looks right and is a no-op here: it governs
NAT-mode WSL, mirrored mode ignores it silently, and the rule reports
`Enabled: True` either way. `-Profile` is scoped to `Private,Domain` because
the default `Any` would open these ports on a `Public` profile too — the
laptop on coffee-shop wifi:

**PowerShell, admin:**

```powershell
New-NetFirewallRule -DisplayName "WSL dev servers (mirrored)" -Direction Inbound -Protocol TCP -LocalPort 3010,8742 -Profile Private,Domain -Action Allow
```

*Verify* from a *different* device on the LAN or the tailnet — not from the
Windows host, whose `localhost` worked before the rule and proves nothing:

```shell
curl -s --connect-timeout 5 -o /dev/null -w '%{http_code}\n' http://<lan-or-tailscale-ip>:<port>/
```

Any HTTP status code means the rule took, including `401`/`404`/`500`; only a
timeout means it did not — check `Get-NetFirewallRule -DisplayName "WSL dev
servers (mirrored)"` exists and that the ports in it match the ones actually
listening.

Remove it with `Remove-NetFirewallRule -DisplayName "WSL dev servers
(mirrored)"`, and edit `-LocalPort` rather than adding a second rule when the
set of ports changes.

If `networkingMode` in `.wslconfig` is `nat` rather than `mirrored`, this rule
type is wrong for it — use the `Get-NetFirewallHyperVRule`/`VMCreatorId`
variant instead. Not written up here; nothing in the fleet runs `nat`.
