#!/bin/sh
# Exercises template/scripts/sync.sh with two clones of one bare remote.
# Not shipped: tests live outside template/. Runs on Linux, macOS, and Git
# Bash on Windows, which is the point of running it in CI on all three.
#
#   sh tests/sync-test.sh

set -eu

repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
sync_script="$repo_root/template/scripts/sync.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

failures=0
pass() { printf 'ok    %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1"; failures=$((failures + 1)); }
check() { # check DESCRIPTION COMMAND...
    desc=$1; shift
    if "$@" >/dev/null 2>&1; then pass "$desc"; else fail "$desc"; fi
}

# The checks run sync.sh against throwaway repos, so they must not inherit
# whatever a developer's global git config does to commits.
GIT_CONFIG_NOSYSTEM=1
HOME="$work/home"
mkdir -p "$HOME"
# Pin the global config inside the sandbox: with XDG_CONFIG_HOME set, git
# would otherwise write --global settings to the real ~/.config/git/config.
XDG_CONFIG_HOME="$HOME/.config"
GIT_CONFIG_GLOBAL="$HOME/.gitconfig"
export GIT_CONFIG_NOSYSTEM HOME XDG_CONFIG_HOME GIT_CONFIG_GLOBAL
git config --global user.name tester
git config --global user.email tester@example.invalid
git config --global init.defaultBranch main
git config --global commit.gpgsign false

git init -q --bare "$work/remote.git"

seed="$work/seed"
git init -q "$seed"
mkdir -p "$seed/scripts" "$seed/tasks"
cp "$sync_script" "$seed/scripts/sync.sh"
echo "first" > "$seed/tasks/a.md"
git -C "$seed" add -A
git -C "$seed" commit -q -m "add: seed"
git -C "$seed" remote add origin "$work/remote.git"
git -C "$seed" push -q -u origin main

clone() { # clone NAME HOST
    git clone -q "$work/remote.git" "$work/$1"
    git -C "$work/$1" config megabrain.host "$2"
}
clone a laptop
clone b desktop
A="$work/a"
B="$work/b"
sync_a() { sh "$A/scripts/sync.sh" "$@"; }
sync_b() { sh "$B/scripts/sync.sh" "$@"; }
remote_has() { # remote_has PATH CONTENT
    [ "$(git -C "$work/remote.git" show "main:$1" 2>/dev/null)" = "$2" ]
}

# --- auto mode respects the per-clone switch -------------------------------

echo "edit" > "$A/tasks/b.md"
check "--auto does nothing while megabrain.sync is unset" sync_a --auto
check "  ...and leaves the change uncommitted" test -n "$(git -C "$A" status --porcelain)"

git -C "$A" config megabrain.sync auto
check "--auto syncs once megabrain.sync=auto" sync_a --auto
check "  ...the working tree is clean" test -z "$(git -C "$A" status --porcelain)"
check "  ...the change reached the remote" remote_has tasks/b.md edit
check "  ...as a sync: commit naming the host" \
    sh -c "git -C '$work/remote.git' log -1 --format=%s main | grep -q '^sync: laptop '"

# --- explicit runs pull, commit, and push ----------------------------------

check "an explicit sync pulls the other clone's change" sync_b
check "  ...the file arrived" test "$(cat "$B/tasks/b.md")" = edit

echo "from b" > "$B/tasks/c.md"
echo "from a" > "$A/tasks/d.md"
check "diverged clones: b syncs" sync_b
check "diverged clones: a syncs and rebases over b" sync_a
check "  ...the remote has both changes" sh -c "
    git -C '$work/remote.git' show main:tasks/c.md | grep -q 'from b' &&
    git -C '$work/remote.git' show main:tasks/d.md | grep -q 'from a'"
check "  ...history stays linear" test "$(git -C "$A" rev-list --merges --count HEAD)" -eq 0

check "a sync with nothing to do succeeds" sync_a

# --- pause and lock ---------------------------------------------------------

check "--pause" sync_a --pause
echo "paused edit" > "$A/tasks/e.md"
check "an explicit sync while paused exits 3" sh -c "sh '$A/scripts/sync.sh'; test \$? -eq 3"
check "--auto while paused exits 0" sync_a --auto
check "  ...and commits nothing" test -n "$(git -C "$A" status --porcelain)"
check "--resume" sync_a --resume
check "the paused edit syncs after --resume" sync_a

mkdir "$A/.git/megabrain-sync.lock"
check "a held lock blocks an explicit sync with exit 3" sh -c "sh '$A/scripts/sync.sh'; test \$? -eq 3"
rmdir "$A/.git/megabrain-sync.lock"

# --- conflicts ----------------------------------------------------------------

sync_b
echo "a's version" > "$A/tasks/a.md"
echo "b's version" > "$B/tasks/a.md"
sync_b
check "a conflicting sync exits 3" sh -c "sh '$A/scripts/sync.sh'; test \$? -eq 3"
check "  ...writes the conflict log" test -s "$A/.git/megabrain-sync-conflicts.log"
check "  ...naming the file" grep -q "tasks/a.md" "$A/.git/megabrain-sync-conflicts.log"
check "  ...leaves no rebase in progress" test ! -d "$A/.git/rebase-merge"
check "  ...parks local work on sync/laptop" \
    sh -c "git -C '$work/remote.git' show sync/laptop:tasks/a.md | grep -q \"a's version\""
check "  ...leaves the remote main branch alone" remote_has tasks/a.md "b's version"

echo "more work" > "$A/tasks/f.md"
check "--auto during a conflict exits 0" sync_a --auto
check "  ...and keeps parking work on sync/laptop" \
    sh -c "git -C '$work/remote.git' show sync/laptop:tasks/f.md | grep -q 'more work'"
check "  ...without touching main" sh -c "! git -C '$work/remote.git' cat-file -e main:tasks/f.md"
check "--status reports the conflict" sh -c "sh '$A/scripts/sync.sh' --status | grep -q 'conflict: unresolved'"

# Resolve the way skills/core/sync.md tells an agent to.
(
    cd "$A"
    git fetch -q origin
    git rebase -q origin/main >/dev/null 2>&1 || true
    echo "merged version" > tasks/a.md
    git add tasks/a.md
    GIT_EDITOR=true git rebase --continue >/dev/null 2>&1
    rm .git/megabrain-sync-conflicts.log
)
check "after resolution, sync succeeds" sync_a
check "  ...the resolution reached main" remote_has tasks/a.md "merged version"
check "  ...and so did the parked work" remote_has tasks/f.md "more work"

# --- failure modes ----------------------------------------------------------

git -C "$A" remote set-url origin "$work/missing.git"
echo "offline" > "$A/tasks/g.md"
check "an unreachable remote fails an explicit sync with exit 1" sh -c "sh '$A/scripts/sync.sh'; test \$? -eq 1"
check "  ...but still records the change locally" test -z "$(git -C "$A" status --porcelain)"
check "an unreachable remote does not fail --auto" sync_a --auto
check "  ...and writes no conflict log" test ! -e "$A/.git/megabrain-sync-conflicts.log"

echo ""
if [ "$failures" -gt 0 ]; then
    echo "$failures check(s) failed"
    exit 1
fi
echo "all checks passed"
