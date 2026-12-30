#!/usr/bin/env bash
# gitleaks over the staged diff, from a pinned image, degrading gracefully
# when there is no Docker daemon to run it in.
#
# This replaces the upstream `gitleaks-docker` pre-commit hook, which is a
# `language: docker_image` hook and therefore hard-fails the commit the
# moment `docker` can't be reached -- Docker Desktop not started, WSL2
# integration off for the distro, or no Docker at all. That turned "I don't
# run containers on this laptop" into "I cannot commit a typo fix".
#
# The invocation is upstream's, verbatim
# (gitleaks/.pre-commit-hooks.yaml at v8.30.1), with --config added to match
# what CI passes. Pinning an exact image rather than using whatever
# `gitleaks` is on PATH is deliberate: a stale distro build is a different
# (and differently-spelled) scanner than the one CI runs.
#
# The version lives in a Dockerfile, not here -- one real manifest
# Dependabot can open a PR against. $GITLEAKS_IMAGE overrides it; the
# repo being committed to never chooses the image.
#
# CI is unaffected by any of this: the gitleaks job in the repo's CI runs the
# same image over full history on a runner that always has Docker, and is
# the enforcement boundary regardless of what a laptop can run.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$(git rev-parse --show-toplevel)"

# shellcheck source=.githooks/checks/secretguard.sh disable=SC1091
. "$HERE/secretguard.sh"

pin_file="$HERE/../docker/gitleaks/Dockerfile"
IMAGE="${GITLEAKS_IMAGE:-$(grep -m1 '^FROM ' "$pin_file" | awk '{print $2}')}"

if ! command -v docker >/dev/null 2>&1; then
    secretguard_require "gitleaks did not run: no docker on PATH" \
        problem="the staged diff was not scanned for credential-shaped strings on this machine" \
        needs="docker, to run the pinned $IMAGE" \
        blocked_by="pre-commit hook 'gitleaks' (.githooks/checks/gitleaks_precommit.sh)" \
        fix="install Docker, or accept the gap: CI runs the same scanner over full history and cannot be bypassed" || exit 1
    exit 0
fi

if ! docker info >/dev/null 2>&1; then
    secretguard_require "gitleaks did not run: docker daemon not reachable" \
        problem="docker is installed but not running, so the staged diff was not scanned on this machine" \
        needs="a running Docker daemon" \
        blocked_by="pre-commit hook 'gitleaks' (.githooks/checks/gitleaks_precommit.sh)" \
        fix="start Docker Desktop / dockerd (WSL2: enable integration for this distro), or commit and let CI scan" || exit 1
    exit 0
fi

config_args=()
if [ -f .gitleaks.toml ]; then
    config_args=(--config "$PWD/.gitleaks.toml")
fi

# --redact is non-negotiable: without it gitleaks prints the secret it found
# into the terminal, turning a near-miss into a real exposure.
#
# A linked worktree keeps its git dir outside $PWD, so that is mounted too.
# The ${x[@]+...} form is for bash before 4.4, where set -u calls an empty
# array unbound.
#
# The container starts with a clean environment, so git in it is told what
# git told this hook. Without that, `commit -a` and `commit <path>` are
# scanned against the wrong index, and a git dir kept apart from its work
# tree (yadm) is not found at all; all three passed with nothing scanned.
common="$(cd "$(git rev-parse --git-common-dir)" && pwd)"
gitdir="$(git rev-parse --absolute-git-dir)"
index="$(git rev-parse --path-format=absolute --git-path index)"
# Read-only and with no network: on a yadm commit the work tree is all of $HOME.
mounts=(-v "$PWD:$PWD:ro")
case "$common/" in "$PWD"/*) ;; *) mounts+=(-v "$common:$common:ro") ;; esac
case "$index" in "$PWD"/* | "$common"/*) ;; *) mounts+=(-v "$index:$index:ro") ;; esac
exec docker run --rm --network none "${mounts[@]}" -w "$PWD" \
    -e "GIT_DIR=$gitdir" -e "GIT_WORK_TREE=$PWD" -e "GIT_INDEX_FILE=$index" -- "$IMAGE" \
    git --pre-commit --redact --staged --verbose ${config_args[@]+"${config_args[@]}"}
