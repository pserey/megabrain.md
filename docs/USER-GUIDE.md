# megabrain user guide

This guide covers day-to-day use of a megabrain at specification version 0.4.0: installing one, talking to it through your agent, growing it, keeping several machines in sync, and upgrading it. The [README](../README.md) is the short version. The [specification](SPEC.md) is the normative reference for people building instances and tools. You do not need to read it to use a brain.

## Install

```bash
curl -fsSL https://megabrain.pserey.dev/install.sh | bash
```

The installer creates `./megabrain`, a plain private git repository with no fork relationship to this one. It asks nothing. It needs `tar`, `git`, `python3`, and either `curl` or `wget`.

| Option | Effect |
|---|---|
| `--dir PATH` | Create the brain at `PATH` instead of `./megabrain` |
| `--version X.Y.Z` | Install that release instead of the latest |
| `--force` | Install into a directory that is not empty |
| `--help` | Show every option |

The installer also writes `.megabrain/lock.json`, which records the version, the release, where it came from, when it was installed, and a hash of every managed file. Upgrades read it to know where you start from. Never edit it by hand.

## First setup

Open your agent in the new repository and say "set up my brain". The agent reads `AGENTS.md`, routes the request to the `onboard` procedure, and interviews you: what you do, which areas of your life you want to track, what you keep about each. It then proposes a structure and builds the first real version of the brain, including your timezone, your domains, and one context note per domain. When it is done it retires the starter task in `tasks/make-this-brain-yours.md`.

You can run onboarding again later, or grow the brain one piece at a time (see [Track something new](#track-something-new)).

## Talking to your brain

`AGENTS.md` holds a dispatch table that maps what you ask for to a procedure file in `skills/core/`. The agent matches on intent, so any phrasing works. Before acting, it re-reads the procedure in full, every time, so an edited procedure takes effect in the next session.

| Ask something like | Procedure |
|---|---|
| "What should I do today?", "what's on my plate" | `briefing` |
| "Add task: renew passport", "remind me to call the bank" | `add-item` |
| "I finished the migration doc", "cancel the gym task" | `complete-item` |
| A link, or "file this paper" | `capture` |
| "Set up my brain", "onboard me" | `onboard` |
| "Start tracking my grant deadlines" | `extend-brain` |
| "Upgrade this brain" | `upgrade` |
| "Sync", "is this machine up to date", "turn on sync" | `sync` |
| "What changed in the rules?", "approve the pending changes" | `review-contract` |

When no row matches, the agent follows the working rules in `AGENTS.md`. Those rules commit it to a few behaviors you can rely on:

- It reports the path of every note it creates or changes, and the metadata it set.
- It does not rewrite prose it did not write unless you ask it to edit that prose.
- A read-only request, such as a briefing, never changes a priority, status, or due date.
- When it cannot get something it needs, such as a missing file or an integration that is down, it says so instead of guessing.

## What is in a brain

A fresh install has this layout. Onboarding and `extend-brain` add to it.

| Path | What it holds |
|---|---|
| `megabrain.md` | The manifest: every declaration about this brain, in YAML frontmatter |
| `AGENTS.md` | Agent root: identity, dispatch table, working rules |
| `tasks/` | Work items that end and get deleted |
| `projects/` | Long-running efforts that accumulate history |
| `context/` | Background for each domain: how it works, constraints, current situation |
| `journal/` | One prose file per day |
| `reading/` | Articles, papers, and links you filed, with a summary |
| `history.md` | One dated line per completed item, append only |
| `archive/` | Finished projects |
| `skills/core/` | Procedures shipped with the standard |
| `skills/adapters/` | One procedure per external system you connect |
| `skills/packs/` | Procedures specific to your own life |
| `scripts/` | The conformance checker and the sync scripts |
| `.megabrain/` | The lock file and the review marker. Tooling owns both |

Every note is a Markdown file with YAML frontmatter. Each note carries a `domain`, such as `work` or `health`, and the date it entered the brain:

```yaml
---
domain: work
status: in_progress
date_added: 2026-07-02
priority: high
due: 2026-07-14
---
```

A directory says what kind of thing a note is. The `domain` key says which part of your life it belongs to. Adding a domain therefore never moves a file.

## How completion works

When a task reaches a final status such as `done` or `cancelled`, the agent appends one dated line to `history.md` and then deletes the note, or archives it, as the manifest declares. Git keeps the deleted file, so nothing is lost, and `history.md` becomes a readable record of everything you finished.

## Track something new

Ask your agent to start tracking it: "track my courses", "I want to log my weight every morning", "keep notes on my advisees". The `extend-brain` procedure picks the right kind of directory, chooses statuses where they apply, declares it in the manifest, and only then creates the directory. Every directory of notes in the brain is declared in `megabrain.md`, so an agent that has never seen your brain learns its whole structure from that one file.

The kind of directory matters. Weight measurements get one file per day, and the date names the file. Meeting notes usually do not, because two meetings can happen on the same day. The agent asks the questions that settle this. The specification lists them in [§5.8](SPEC.md#58-choosing-an-archetype-non-normative) if you want to see the reasoning.

## Connect external systems

An integration is a system the agent queries live, such as an issue tracker, a calendar, or an inbox. To add one, ask your agent to set it up. It writes an adapter in `skills/adapters/` and declares the integration in the manifest with three settings:

- An identifier, used in notes as `external_id: tracker:PROJ-123` to point back at the record.
- An intake mode. `sweep` lets the agent check the system during routines like the daily briefing. `on_demand` means the agent checks it only when you ask.
- A write policy. `read_only` (the default), `on_request`, or `autonomous` with a list of the exact operations allowed.

The brain never copies an external system's records. It keeps what that system does not know, such as your priorities across domains, your reasoning, and your decisions, plus a pointer to the record. The agent also never creates notes from an external system on its own: it shows you candidates and waits for you to pick.

## Sync across machines

Git is the sync mechanism. Automatic sync is off by default and is set per machine. To turn it on, ask your agent, or run:

```bash
scripts/sync-install.sh
```

This installs a timer: a systemd user timer or cron on Linux, a launchd agent on macOS, or a Task Scheduler task on Windows (run it from Git Bash). Every 2 minutes by default, or every N with `--interval N`, `scripts/sync.sh` commits the working tree as a `sync:` commit, rebases onto the remote, and pushes. Claude Code hooks also run it at the start and end of each session.

Before you turn it on, check that the clone has a remote, that git `user.name` and `user.email` are set, and that `.gitignore` covers anything that must stay on this machine. Sync pushes every file git does not ignore.

| Command | Effect |
|---|---|
| `scripts/sync.sh` | Sync now |
| `scripts/sync.sh --status` | Show whether sync is on, paused, or blocked by a conflict |
| `scripts/sync.sh --pause` / `--resume` | Stop and restart all runs on this machine |
| `scripts/sync-install.sh --uninstall` | Turn automatic sync off for this machine |

When two machines change the same lines, sync does not guess. It pushes this machine's work to a branch named `sync/<machine>`, writes `.git/megabrain-sync-conflicts.log`, and stops touching the main branch. Your agent sees the file at the start of the next session, tells you, and resolves the conflict with you.

## Review changes to the rules

The contract layer is the set of files that decide how the brain behaves: `megabrain.md`, `AGENTS.md`, everything in `skills/`, and harness files such as `CLAUDE.md` and `.claude/settings.json`. Changes to them sync like everything else, but they stay pending until you approve them.

`.megabrain/reviewed.json` records the approved version of each of those files. Anything that differs from it shows up as a `contract-review` warning in the checker. Ask your agent "what changed in the rules?" to see the pending changes, and approve them in your own words. The agent never approves them for you.

## Check conformance

```bash
scripts/doctor.sh
```

The checker validates the brain against the `spec_version` in its manifest and reports each problem by requirement identifier, such as `S-1` for a note missing its `domain`. It exits non-zero on any violation. Pending reviews, unresolved sync conflicts, and files that look pushed by accident are warnings. Add `--format json` for machine-readable output, or `--list-checks` to see every check.

## Upgrade

Ask your agent to upgrade the brain. It follows `skills/core/upgrade.md`:

1. Pauses sync and checks that the working tree is clean.
2. Tags a rollback point, `pre-upgrade-<version>`.
3. Runs the checker against your current version.
4. Applies each migration pack in version order.
5. Replaces the managed files, then runs the checker against the new version.
6. Rewrites the lock file and reports what it applied.

There is no script to run instead. Some migration steps are judgment calls about your own content, such as restructuring the manifest around what you wrote, and only the agent can make them.

To undo an upgrade, ask your agent, or reset to the rollback tag yourself:

```bash
git reset --hard pre-upgrade-<version> && git clean -fd
```

### Brains created before 0.2.0

A 0.1.0 brain has no upgrade procedure, so the agent has nothing to route "upgrade" to. Follow the one-time bootstrap in [migrations/0.2.0/BOOTSTRAP.md](../migrations/0.2.0/BOOTSTRAP.md), which gives you a block to paste into your agent. After that, "upgrade this brain" works.

## Files the standard owns

Upgrades work because every shipped file is on one side of a line.

- Managed files belong to the standard. These are the core procedures in `skills/core/` and the scripts in `scripts/`, listed in [`MANAGED`](../MANAGED). An upgrade replaces them wholesale.
- Everything else is yours. An upgrade leaves it alone, unless a migration step says it must change a specific piece of content, such as a renamed status value.
- `AGENTS.md` and `megabrain.md` sit between the two. The standard owns their structure and you own their content. They are never overwritten: when their structure changes, the migration tells your agent what to edit, and it works around what you wrote.

You can edit a managed file, but the next upgrade overwrites it. The lock file's hashes let the agent notice, and it warns you by file name before replacing anything you changed. Your version stays in git history and under the rollback tag. To change how the brain behaves for good, write your own procedure in `skills/packs/` instead.

## Working on the standard

This section is for people changing megabrain.md itself, not their own brain.

| Path | What it is |
|---|---|
| [`docs/SPEC.md`](SPEC.md) | The normative specification |
| `template/` | What an install produces, packed into the release tarball |
| `migrations/` | One pack per release that changes a conformance requirement |
| `install.sh` | The installer |
| `MANAGED` | The managed-file set of this release |
| `VERSION` | The spec version this tree builds |
| `tools/build-release.sh` | Builds the release tarball |
| `tests/` | Tests for the shipped scripts, run in CI on Linux, macOS, and Windows |

A change to `docs/SPEC.md` that alters any conformance requirement needs a migration pack under `migrations/<version>/` and a release. [AUTHORING-MIGRATIONS.md](AUTHORING-MIGRATIONS.md) walks through writing one from the diff since the last tag.

To test a build locally without publishing a release:

```bash
tools/build-release.sh
bash install.sh --tarball dist/megabrain-template.tar.gz --dir /tmp/test
```
