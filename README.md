# megabrain.md

> *"Megabrain, ativar."*

A megabrain is a second brain you keep in a private git repository of plain Markdown files, and that your AI agent reads and writes for you. You talk to your agent. It plans your day, files what you read, records what you finish, and grows the brain when you start tracking something new.

This repository holds the [specification](docs/SPEC.md) and the template every brain is installed from.

## What you can use it for

- **A daily briefing.** Ask "what should I do today?" and get your open work across every part of your life, with priorities and due dates.
- **One place for everything you track.** Tasks, long-running projects, courses, papers, advisees, grant deadlines, body measurements. You decide what exists, and your agent sets it up.
- **Context your agent keeps.** One note per area of your life explains how it works: your constraints, your cadences, your current situation. Every session starts from that context instead of from zero.
- **A reading inbox.** Paste a link and the agent files it with a summary.
- **A record of what you finished.** Completing an item adds a dated line to `history.md` before the note goes away, and git keeps the note itself.
- **Live links to other systems.** Connect an issue tracker or calendar. The agent queries it when needed and keeps only your own notes and decisions in the brain.

Two people with nothing in common can both use one: an engineer who also studies keeps `tasks/` and `projects/`, while a professor keeps `courses/`, `advisees/`, `papers/`, and `grants/`. The rules the agent follows are the same.

## Get started

1. Install a brain:

   ```bash
   curl -fsSL https://megabrain.pserey.dev/install.sh | bash
   ```

   This creates `./megabrain`, a private git repository. Pass `--dir ~/brain` to put it somewhere else. You can also hand this command to your agent and let it run it.

2. Open your agent in the new repository and say:

   ```
   Set up my brain.
   ```

   The agent interviews you about what you do and what you want to track, then builds the first real version of the brain: your timezone, your areas of life, and the directories and notes that fit them.

3. Use it. Ask for your briefing, add tasks, paste links, say when you finish something. To keep several machines in sync, ask your agent to turn on sync on each one.

The installer asks no questions, because shaping the brain is the agent's job. You can still read and edit every file by hand. It is Markdown under git.

## How it works

- **Files are the source of truth.** There is no database, app, or build step. Obsidian, a text editor, and your agent all read the same files.
- **`megabrain.md` describes the brain.** Its frontmatter lists your domains, your directories, and their statuses, so an agent learns your brain in one read.
- **Procedures live in the repository.** `AGENTS.md` routes each request to a procedure in `skills/`. The procedures travel with your data and work with any agent that can read and write files.
- **Your agent upgrades the brain.** When a new release lands, ask your agent to upgrade. It tags a rollback point, applies each migration, and checks the result.
- **You approve rule changes.** Edits to the manifest, `AGENTS.md`, or procedures sync like anything else, but stay pending until you approve them.

The [user guide](docs/USER-GUIDE.md) covers each of these in detail, along with sync, integrations, the conformance checker, and upgrading brains created before 0.2.0.

## Contributing

Changes to the specification that alter a conformance requirement need a migration pack and a release. See [Working on the standard](docs/USER-GUIDE.md#working-on-the-standard) for the repository layout and [AUTHORING-MIGRATIONS.md](docs/AUTHORING-MIGRATIONS.md) for writing a migration pack.
