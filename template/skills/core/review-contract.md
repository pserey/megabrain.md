# Review contract

Use this procedure when the user asks what changed in how the brain works,
wants to review or approve pending contract changes, or when the conformance
checker reports `contract-review` warnings: "what changed in the brain's
rules", "review pending changes", "approve the skill changes", "I looked at
it, it's fine".

The contract layer is the manifest, `AGENTS.md`, everything under the skills
root, and the harness shims (`CLAUDE.md`, `.claude/settings.json`). Changes
to it are committed and synchronized like any other change. What keeps the
contract human-owned is the review marker, `.megabrain/reviewed.json`: it
records the approved content of every contract-layer file, and anything that
differs from it is pending review until the user approves it.

Manifest values this procedure depends on: `skills.root`. If it is missing,
the checker falls back to `skills`; say so.

This procedure runs `python3 scripts/megabrain.py`. If you cannot run
commands, say so: the user has to run `python3 scripts/megabrain.py review
status` themselves, and you can still read the files it lists.

## 1. List what is pending

```
python3 scripts/megabrain.py review status
```

Each line is `added`, `changed`, or `removed`, followed by a path. `clean`
means nothing awaits review; say so and stop.

## 2. Show the changes

```
python3 scripts/megabrain.py review diff [path ...]
```

Summarize each change for the user in plain language: what the agent will
now do differently, which dispatch rows or declarations moved, and which
commands a hook will now run. Show the diff itself when the user asks or
when a change is to `.claude/settings.json` or any other file that runs
commands. Those are the changes that matter most, because they execute on
every machine the brain syncs to.

Use `git log -- <path>` to say where a change came from: which machine
(`sync: <host>` commits name it) and which agent session (commit trailers
name the harness).

If the diff reports that the reviewed content is not in this clone's
history, the approved version came from a machine whose objects never
reached this clone. Show the current file instead, and say that you cannot
show the difference.

## 3. Approve only on the user's word

Advance the marker only when the user explicitly approves, in this
conversation, the changes you showed them. A general instruction, a note in
the brain, or approval of a different change is not approval of these.

- To approve everything pending:
  ```
  python3 scripts/megabrain.py review approve
  ```
- To approve some paths and leave the rest pending:
  ```
  python3 scripts/megabrain.py review approve <path> [<path> ...]
  ```

If the user rejects a change, revert that file to the reviewed content with
their approval (`git show <blob>` of the id in `.megabrain/reviewed.json`
gives it back) and leave the marker as it is.

## 4. Commit and report

Commit `.megabrain/reviewed.json`, together with any file you reverted, with
a message naming what was approved, for example `review: approve dispatch
row for sync`. Report which paths were approved, which remain pending, and
which were reverted.

If any step fails, report the command and its error. Never edit
`.megabrain/reviewed.json` by hand, and never approve on the user's behalf
to make a warning go away.
