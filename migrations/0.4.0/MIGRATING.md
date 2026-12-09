---
from: "0.3.0"
to: "0.4.0"
steps:
  - id: approve-contract-baseline
    kind: programmatic
    runtime: bash
    script: steps/01-approve-contract-baseline.sh
    summary: Write the review marker from the contract layer as committed at HEAD [G-6]
    verify: review-marker
  - id: rewrite-version-control-rules
    kind: agentic
    runtime: bash
    summary: Replace the Version control section of AGENTS.md and add the sync and review-contract dispatch rows
    verify: agents-skeleton
  - id: add-sync-hooks
    kind: agentic
    runtime: bash
    summary: Track .claude/settings.json and give it SessionStart and Stop hooks that run scripts/sync.sh
    verify: sync-hooks
  - id: bump-spec-version
    kind: programmatic
    runtime: bash
    script: steps/02-bump-spec-version.sh
    summary: Declare spec_version 0.4.0 in the manifest
    verify: lock-present
---

# Migrating 0.3.0 to 0.4.0

0.4.0 makes a brain usable from several machines without anyone deciding
when to push or pull. It ships `scripts/sync.sh`, which commits the working
tree, rebases onto the remote, and pushes; `scripts/sync-install.sh`, which
runs it from a timer on Linux, macOS, or Windows; and Claude Code hooks that
run it at the start and end of each session. Automatic sync is opt-in per
machine and stays off after this upgrade: nothing here turns it on.

The release also changes [G-3]. Up to 0.3.0 agents could not commit the
contract layer — manifest, `AGENTS.md`, procedures — and left changes in the
working tree for the user. With sync, that strands those changes on the
machine that made them. From 0.4.0 the contract layer is committed and synced
like everything else, and stays human-owned through a review marker,
`.megabrain/reviewed.json`: the checker reports every contract file that
differs from it until the user approves the change.

The new scripts and the `sync` and `review-contract` procedures are managed
files; the upgrade installs them after this pack. Expect the final report to
list the new core procedures and the `AGENTS.md` edits below as pending
review: that is the marker doing its job, and approving them is part of
approving the upgrade.

## Step 1 — `approve-contract-baseline`

Writes `.megabrain/reviewed.json` from the contract layer as committed at
HEAD. Under 0.3.0's [G-3], committed contract changes were approved
changes, so HEAD is the approved state. The working tree is not used:
earlier packs in a longer chain may already have edited `AGENTS.md`, and
those edits belong in the review, not in the baseline.

The script runs the release's own checker, found next to this pack in the
release tarball. It is a no-op when the marker already exists.

## Step 2 — `rewrite-version-control-rules`

Two edits to `AGENTS.md`. It is managed in structure and owned by the
instance in content ([D-2]), so edit around what the user wrote: change
only what is described here, and do not reformat the file.

**The dispatch rows.** Add these two rows at the end of the dispatch table,
after the `upgrade` row and after any rows the user added:

```
| Syncing this brain, "push my changes", "is this machine up to date", turning sync on or off, a sync conflict | `skills/core/sync.md` |
| Reviewing or approving changes to how the brain works, "what changed in the rules", "approve the pending changes", `contract-review` warnings | `skills/core/review-contract.md` |
```

**The Version control section.** Replace the bullets that say agents may
commit the content layer and must not commit the contract layer with these
three. Keep the bullet about the harness trailer, and keep any bullet the
user added that does not contradict these:

```
- Every change is committed and synchronized, contract layer included. When
  a procedure finishes writing and you can run git, commit what it wrote
  with a message saying what changed; changes nobody commits are swept up
  by sync as `sync:` commits.
- The **contract layer** — `megabrain.md`, `AGENTS.md`, anything in
  `skills/`, `CLAUDE.md`, `.claude/settings.json` — stays human-owned
  through review, not through withholding commits. When you change it, tell
  the user it awaits their review. Never approve a review on the user's
  behalf: `.megabrain/reviewed.json` changes only on their explicit word, in
  the moment.
- If `.git/megabrain-sync-conflicts.log` exists, a sync conflict is
  unresolved on this machine. Tell the user before doing anything else, and
  resolve it through `skills/core/sync.md` when they agree.
```

If the instance's skills root is not `skills`, write its declared root in
the second bullet. If the user added a bullet that restates the old rule
(for example, "never commit procedures"), it now contradicts [G-3]: show it
to the user and ask whether to drop it, rather than deciding yourself.

If the dispatch table or the Version control section cannot be found, stop
and report it. An `AGENTS.md` that has left the skeleton of [R-17] is a
conformance problem to raise with the user, not something to repair here.

Both rows point at procedures that do not exist yet at this point in the
chain; they arrive with the managed files after the last pack, which is when
a `verify` run of `agents-skeleton` means anything.

## Step 3 — `add-sync-hooks`

Claude Code reads hooks from `.claude/settings.json`. The template has always
ignored `.claude/`, so this file was local to each machine. It now has to be
tracked: the hooks are what syncs a machine at the start and end of a
session, and every clone needs the same ones.

1. In `.gitignore`, replace the line `.claude/` with these two lines, so
   that the directory stays ignored except for the one file:
   ```
   .claude/*
   !.claude/settings.json
   ```
   The two-line form is required: git cannot re-include a file inside a
   directory that is itself excluded. If `.gitignore` has no `.claude/`
   line, add nothing.
2. If `.claude/settings.json` does not exist, create it with exactly this
   content:
   ```json
   {
     "hooks": {
       "SessionStart": [
         {
           "hooks": [
             {
               "type": "command",
               "command": "sh \"$CLAUDE_PROJECT_DIR/scripts/sync.sh\" --auto",
               "timeout": 60
             }
           ]
         }
       ],
       "Stop": [
         {
           "hooks": [
             {
               "type": "command",
               "command": "nohup sh \"$CLAUDE_PROJECT_DIR/scripts/sync.sh\" --auto >/dev/null 2>&1 &"
             }
           ]
         }
       ]
     }
   }
   ```
3. If it already exists, add those two hook entries to its `hooks` map and
   leave every other key as it is. Then tell the user that this file will
   now be committed and synced to every machine. Anything in it that belongs
   to one machine only should move to `.claude/settings.local.json`, which
   stays ignored. Ask before moving anything.

The hooks call `sync.sh --auto`, which does nothing until the user turns sync
on for that machine, so adding them changes nothing by itself.

An instance whose users never run Claude Code still gets the file. It is
inert without Claude Code, and it is what `sync-hooks` checks for. If the
user explicitly does not want it, skip step 2 and say so: `sync-hooks` only
reports on a file that exists.

## Step 4 — `bump-spec-version`

Rewrites `spec_version` in the manifest frontmatter to `0.4.0`, leaving every
other declaration untouched. A no-op on a manifest already at `0.4.0`; refuses
any version other than `0.3.0`, which would mean the pack is out of order.

## After the upgrade

Offer to turn on automatic sync for this machine, through
`skills/core/sync.md`, once the user has approved and committed the upgrade.
Each machine opts in separately, and each needs the upgrade pulled first.
