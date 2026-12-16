#!/bin/sh
# Tests for dotfiles-deps: a present tool is silent, a missing required one is
# named with its package and fails the run, a missing optional one is named and
# does not, a custom check row runs its own check, rows of the other platform
# are ignored, and the shipped list parses for both platforms.
# Run: sh .local/bin/dotfiles-deps.test.sh   (~1 s, no network, invented tool names)
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; DEPS="$HERE/dotfiles-deps"
pass=0; fail=0; W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
ok()  { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL: $1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/    /'; }
eq()  { [ "$1" = "$2" ] && ok || bad "$3: expected '$2', got '$1'"; }

mkdir "$W/bin"; printf '#!/bin/sh\nexit 0\n' > "$W/bin/here-tool"; chmod +x "$W/bin/here-tool"
cat > "$W/list" <<'EOF'
# comment line
macos  required  here-tool   pkg-here
macos  required  gone-req    pkg-req
macos  optional  gone-opt    pkg-opt
macos  required  custom-ok   pkg-c   test 1 = 1
macos  required  custom-bad  pkg-d   test 1 = 2
linux  required  linux-only  pkg-l
EOF
run() { PATH="$W/bin:$PATH" sh "$DEPS" --list "$W/list" "$@" 2>&1; }

out=$(run --platform macos); rc=$?
eq "$rc" 1 "a missing required tool exits 1"
echo "$out" | grep -q 'missing: gone-req (required), package: pkg-req' && ok || bad "names the missing required tool and its package" "$out"
echo "$out" | grep -q 'missing: gone-opt (optional), package: pkg-opt' && ok || bad "names the missing optional tool" "$out"
echo "$out" | grep -q 'missing: custom-bad' && ok || bad "a failing custom check is missing" "$out"
echo "$out" | grep -q 'here-tool\|custom-ok\|linux-only' && bad "present tools and other platforms stay silent" "$out" || ok
echo "$out" | grep -q 'macos: 2 required and 1 optional missing, of 5 listed' && ok || bad "summary line counts" "$out"

printf 'macos  optional  gone-opt  pkg-opt\nmacos  required  here-tool  pkg-here\n' > "$W/list2"
out=$(PATH="$W/bin:$PATH" sh "$DEPS" --list "$W/list2" --platform macos 2>&1); rc=$?
eq "$rc" 0 "only an optional tool missing exits 0"

out=$(run --platform plan9); rc=$?
eq "$rc" 2 "a platform with no rows is an error"

out=$(sh "$DEPS" --bogus 2>&1); rc=$?
eq "$rc" 2 "an unknown flag is a usage error"

# the shipped list: every row has five-plus fields' worth of shape and both platforms have rows
for p in macos linux; do
  n=$(awk -v p="$p" '$1==p && ($2=="required"||$2=="optional") && NF>=4' "$HERE/../../.config/dotfiles/deps.list" | wc -l)
  [ "$n" -gt 0 ] && ok || bad "shipped list has well-formed rows for $p"
done
bad_rows=$(awk '$1!~/^#/ && NF>0 && !(($1=="macos"||$1=="linux") && ($2=="required"||$2=="optional") && NF>=4)' "$HERE/../../.config/dotfiles/deps.list")
[ -z "$bad_rows" ] && ok || bad "every shipped row is platform, kind, command, package" "$bad_rows"

# RUNBOOK step 1 and README's Mac section install exactly the list's packages,
# per package manager. The first matching line in each file is the one checked.
R="$HERE/../../RUNBOOK.md"; M="$HERE/../../README.md"; L="$HERE/../../.config/dotfiles/deps.list"
pkgs()    { awk -v p="$1" '$1==p && $4!="-" {print $4}' "$L" | sort -u | tr '\n' ' '; }
line()    { grep -o "$2[^#]*" "$1" | head -1 | sed "s/^$2//" | tr ' ' '\n' | grep . | sort -u | tr '\n' ' '; }
eq "$(line "$R" 'brew install ')"        "$(pkgs macos)" "RUNBOOK brew line matches the list"
eq "$(line "$R" 'sudo port install ')"   "$(pkgs macos)" "RUNBOOK MacPorts line matches the list"
eq "$(line "$R" 'apt-get install -y ')"  "$(pkgs linux)" "RUNBOOK apt line matches the list"
eq "$(line "$M" 'brew install ')"        "$(pkgs macos)" "README brew line matches the list"
eq "$(line "$M" 'sudo port install ')"   "$(pkgs macos)" "README MacPorts line matches the list"

echo "dotfiles-deps tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
