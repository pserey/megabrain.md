#!/bin/sh
# megabrain sync [G-8].
#
# Records the working tree as a sync commit, integrates the remote with a
# rebase, and pushes. Run by an OS timer (see sync-install.sh), by harness
# hooks, or by hand. Every run is the same three steps, so a machine that is
# switched off a minute after an edit has already handed that edit over.
#
# This is a managed file. It is replaced wholesale on upgrade, and local edits
# are overwritten -- they survive only in git history.
#
# Usage, from anywhere inside the instance:
#   scripts/sync.sh            sync now
#   scripts/sync.sh --auto     sync only if this clone opted in; used by
#                              timers and hooks, never fails loudly
#   scripts/sync.sh --status   show whether sync is on, paused, or blocked
#   scripts/sync.sh --pause    stop every sync in this clone until --resume
#   scripts/sync.sh --resume   undo --pause
#
# Per-clone switch [G-11]:   git config megabrain.sync auto   (or off)
# Per-clone host name:      git config megabrain.host <name> (optional)
#
# State kept inside .git/, so none of it can ever be committed:
#   megabrain-sync.lock/            held while a sync runs
#   megabrain-sync.paused           present while sync is paused
#   megabrain-sync-conflicts.log    present only while a conflict is
#                                   unresolved [G-10]; see skills/core/sync.md
#
# Exit status (explicit runs): 0 synced or nothing to do, 1 failed (offline,
# auth, commit error), 2 usage or environment error, 3 blocked (paused,
# another sync running, an unresolved conflict, an operation in progress).
# With --auto the exit status is always 0: a timer or hook must never be
# interrupted by a sync problem [G-12].

set -u

mode=run
case "${1:-}" in
    "") ;;
    --auto) mode=auto ;;
    --status) mode=status ;;
    --pause) mode=pause ;;
    --resume) mode=resume ;;
    -h|--help)
        sed -n '2,/^$/s/^# \{0,1\}//p' "$0"
        exit 0
        ;;
    *)
        printf 'sync: unknown option %s (try --help)\n' "$1" >&2
        exit 2
        ;;
esac

say() { printf 'sync: %s\n' "$*" >&2; }

# finish STATUS -- exit, except that --auto always exits 0.
finish() {
    if [ "$mode" = auto ]; then
        exit 0
    fi
    exit "$1"
}

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(dirname -- "$script_dir")
cd "$root" || finish 2

if ! command -v git >/dev/null 2>&1; then
    say "git is required but was not found on PATH"
    finish 2
fi
if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    say "$root is not a git repository"
    finish 2
fi

git_dir=$(git rev-parse --absolute-git-dir) || finish 2
lock_dir="$git_dir/megabrain-sync.lock"
pause_flag="$git_dir/megabrain-sync.paused"
conflict_log="$git_dir/megabrain-sync-conflicts.log"
setting=$(git config --get megabrain.sync 2>/dev/null || true)

# ---- modes that do not sync ------------------------------------------------

case "$mode" in
    pause)
        : > "$pause_flag" && echo "sync: paused in this clone; resume with scripts/sync.sh --resume"
        exit $?
        ;;
    resume)
        rm -f "$pause_flag" && echo "sync: resumed"
        exit $?
        ;;
    status)
        echo "automatic sync: ${setting:-off} (git config megabrain.sync)"
        if [ -e "$pause_flag" ]; then echo "paused: yes"; else echo "paused: no"; fi
        if [ -d "$lock_dir" ]; then echo "running: yes"; else echo "running: no"; fi
        if [ -s "$conflict_log" ]; then
            echo "conflict: unresolved -- follow skills/core/sync.md"
            sed 's/^/  /' "$conflict_log"
        else
            echo "conflict: none"
        fi
        exit 0
        ;;
esac

if [ "$mode" = auto ] && [ "$setting" != auto ]; then
    exit 0
fi

if [ -e "$pause_flag" ]; then
    [ "$mode" = auto ] || say "sync is paused in this clone (scripts/sync.sh --resume)"
    finish 3
fi

# ---- lock --------------------------------------------------------------------

# mkdir is atomic on every platform this runs on, unlike flock, which macOS
# and Git for Windows do not ship. A lock older than ten minutes belongs to a
# run that was killed (a machine suspended mid-push) and is taken over.
take_lock() {
    mkdir "$lock_dir" 2>/dev/null && return 0
    if [ -n "$(find "$lock_dir" -maxdepth 0 -mmin +10 2>/dev/null)" ]; then
        rm -rf "$lock_dir"
        mkdir "$lock_dir" 2>/dev/null && return 0
    fi
    return 1
}

if ! take_lock; then
    [ "$mode" = auto ] || say "another sync is running in this clone"
    finish 3
fi
trap 'rmdir "$lock_dir" 2>/dev/null' EXIT
trap 'exit 130' INT TERM

# ---- guards ----------------------------------------------------------------

for marker in rebase-merge rebase-apply MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG; do
    if [ -e "$git_dir/$marker" ]; then
        say "a git operation is in progress ($marker); not syncing until it finishes"
        finish 3
    fi
done

branch=$(git symbolic-ref --quiet --short HEAD) || {
    say "HEAD is detached; not syncing"
    finish 3
}

host=$(git config --get megabrain.host 2>/dev/null || true)
if [ -z "$host" ]; then
    host=$(hostname 2>/dev/null || uname -n 2>/dev/null || echo unknown)
fi
host=$(printf '%s' "$host" | tr '[:upper:]' '[:lower:]' | sed 's/\..*$//; s/[^a-z0-9-]/-/g')
[ -n "$host" ] || host=unknown

# Never wait for a prompt nobody will answer.
GIT_TERMINAL_PROMPT=0
GIT_EDITOR=true
export GIT_TERMINAL_PROMPT GIT_EDITOR
if [ -z "${GIT_SSH_COMMAND:-}" ] && [ -z "$(git config --get core.sshCommand 2>/dev/null)" ]; then
    GIT_SSH_COMMAND="ssh -o BatchMode=yes"
    export GIT_SSH_COMMAND
fi

# ---- 1. record -------------------------------------------------------------

# Everything not ignored is staged [G-9]: a sync commit is a record of the
# working tree, not a curated change. --no-verify because a commit hook that
# prompts or rejects would stall the timer forever.
git add -A || {
    say "could not stage the working tree"
    finish 1
}
if ! git diff --cached --quiet; then
    stamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    git commit -q --no-verify -m "sync: $host $stamp" || {
        say "could not create the sync commit (is user.name/user.email set?)"
        finish 1
    }
fi

remote=$(git config --get "branch.$branch.remote" 2>/dev/null || true)
[ -n "$remote" ] || remote=origin
if ! git remote get-url "$remote" >/dev/null 2>&1; then
    [ "$mode" = auto ] || say "no remote '$remote'; changes are committed locally only"
    finish 0
fi
remote_branch=$(git config --get "branch.$branch.merge" 2>/dev/null || true)
remote_branch=${remote_branch#refs/heads/}
[ -n "$remote_branch" ] || remote_branch=$branch
tracking="refs/remotes/$remote/$remote_branch"
side_branch="sync/$host"

# While a conflict is unresolved, keep handing work over on the side branch
# and leave the main branch alone; the agent resolves it [G-10].
park() {
    if git push -q --force "$remote" "HEAD:refs/heads/$side_branch" 2>/dev/null; then
        return 0
    fi
    say "could not push to $remote/$side_branch"
    return 1
}

if [ -s "$conflict_log" ]; then
    park
    echo "megabrain sync: unresolved conflict on $branch -- local work is on $remote/$side_branch; follow skills/core/sync.md"
    finish 3
fi

# ---- 2. integrate and 3. push ----------------------------------------------

record_conflict() {
    files=$1
    git rebase --abort >/dev/null 2>&1
    park && parked="pushed to $remote/$side_branch" || parked="NOT pushed; still only on this machine"
    {
        echo "time: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "host: $host"
        echo "branch: $branch, integrating $remote/$remote_branch"
        echo "local work: $parked"
        echo "conflicting files:"
        printf '%s\n' "$files" | sed 's/^/  /'
    } > "$conflict_log"
    echo "megabrain sync: conflict integrating $remote/$remote_branch -- local work $parked; follow skills/core/sync.md"
    finish 3
}

attempt=1
while :; do
    if ! git fetch -q "$remote" 2>/dev/null; then
        [ "$mode" = auto ] || say "could not reach $remote; will retry on the next run"
        finish 1
    fi

    if git rev-parse -q --verify "$tracking" >/dev/null; then
        if ! git merge-base --is-ancestor "$tracking" HEAD; then
            if ! git rebase -q "$tracking" >/dev/null 2>&1; then
                record_conflict "$(git diff --name-only --diff-filter=U 2>/dev/null)"
            fi
        fi
        [ "$(git rev-list --count "$tracking..HEAD")" -gt 0 ] || finish 0
    fi

    if git push -q "$remote" "HEAD:refs/heads/$remote_branch" 2>/dev/null; then
        finish 0
    fi

    # Rejected: another machine pushed between our fetch and push. Retry.
    if [ "$attempt" -ge 3 ]; then
        say "push to $remote/$remote_branch was rejected $attempt times; will retry on the next run"
        finish 1
    fi
    attempt=$((attempt + 1))
done
