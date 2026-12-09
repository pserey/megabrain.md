# Sync

Use this procedure when the user asks to sync the brain, turn automatic sync
on or off, check whether this machine is up to date, or when a sync conflict
is reported: "sync", "push my changes", "is this machine up to date", "turn
on sync", "stop syncing this laptop", a `megabrain sync: conflict` message,
or a `.git/megabrain-sync-conflicts.log` file that exists.

Sync keeps every clone of the brain current without anyone deciding when to
push or pull. `scripts/sync.sh` records the working tree as a `sync:`
commit, rebases onto the remote, and pushes. A timer runs it every few
minutes and harness hooks run it at the start and end of agent sessions.
Sync commits are a record of the working tree, not curated history, so the
meaningful commits are still the ones procedures make.

Manifest values this procedure depends on: none. Sync is configured per
clone in git config, never in the manifest, because the manifest is shared
by every clone and the choice is per machine.

This procedure runs commands. If you cannot run commands, say so and give
the user the command to run for the step they asked about.

## Sync now

```
scripts/sync.sh
```

Exit status 0 means synced or nothing to do. 1 means the remote could not be
reached or a commit failed; the change is still committed locally and the
next run retries. 3 means sync is blocked: paused, already running, an
operation in progress, or an unresolved conflict. Report the message the
script printed.

## Turn automatic sync on or off for this machine

Turning it on sets `git config megabrain.sync auto` and installs a timer: a
systemd user timer or cron on Linux, a launchd agent on macOS, a Task
Scheduler task on Windows (run from Git Bash).

```
scripts/sync-install.sh
scripts/sync-install.sh --uninstall
scripts/sync-install.sh --status
```

Ask before turning it on. Once it is on, everything not ignored is committed
and pushed: check that the clone has a remote, that git `user.name` and
`user.email` are set, and that `.gitignore` covers anything that must not
leave this machine. The installer warns about the first two. The
`sync-hygiene` check of `scripts/doctor.sh` lists large files and
draft-looking files that would be pushed.

`scripts/sync.sh --status` shows the switch, the pause flag, and any
unresolved conflict.

## Resolve a conflict

When two machines changed the same lines, the script does not guess. It
aborts the rebase and pushes this machine's work to the branch `sync/<host>`
so that nothing is stranded. It writes `.git/megabrain-sync-conflicts.log`
with the files involved and leaves the main branch alone until the conflict
is resolved. That file exists only while a conflict is unresolved: its
presence is the signal.

1. Read `.git/megabrain-sync-conflicts.log` and tell the user which files
   conflict and where their local work is parked.
2. Pause sync so the timer does not run during the resolution:
   `scripts/sync.sh --pause`.
3. Rebase onto the remote: `git fetch` and `git rebase <remote>/<branch>`,
   using the remote and branch the log names.
4. For each conflicting file, read both sides and merge them. Notes are
   prose: keep everything both machines wrote unless the two versions say
   contradictory things. In that case ask the user which is right, and never
   pick one silently. Append-only logs keep every line from both sides, in
   date order. A conflict in the contract layer (manifest, `AGENTS.md`,
   skills, hook files) is always the user's call: show both versions and
   ask.
5. `git add` each resolved file and `git rebase --continue` until the rebase
   finishes.
6. Delete `.git/megabrain-sync-conflicts.log`, then `scripts/sync.sh
   --resume` and `scripts/sync.sh`.
7. Once the sync succeeds, delete the parked branch: `git push <remote>
   --delete sync/<host>`.
8. Report which files conflicted, how each was resolved, and that the sync
   went through.

If the rebase cannot be finished, `git rebase --abort` restores the state
the script left. Leave the log in place, resume nothing, and report what
blocked you. The user's work is safe on `sync/<host>` and on this machine.

Never force-push the main branch, never delete the conflict log without
resolving the conflict, and never resolve a conflict by discarding one
side's changes without the user's approval.
