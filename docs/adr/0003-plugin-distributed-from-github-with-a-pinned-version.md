# 0003. The plugin is distributed from a GitHub marketplace with a pinned version

- Status: Accepted
- Date: 2026-12-28
- Deciders: repository owner
- Related: docs/specs/quality-hooks/design.md (REQ-quality-hooks-5.1 to 5.4), ADR 0001

## Context and problem statement

Until version 0.5.0 the `harness` marketplace is declared with a `directory`
source that points at a local clone. Claude Code reads the plugin straight
from that working tree, so an edit made on any branch is live in every project
of the machine before it is reviewed or merged, and every machine needs the
clone at a known absolute path. The repository is now public on GitHub.

## Decision drivers

- A change must not reach the projects before it is released.
- Versioned settings must hold no machine-specific path.
- A project cloned on another machine should find the plugin from its own
  `.claude/settings.json`.
- Claude Code pins a plugin to the `version` of its `plugin.json`; without a
  version, users follow every commit.

## Considered options

1. `github` source, `version` set in `plugin.json`.
2. `github` source, no version: every pushed commit is the current version.
3. Keep the `directory` source.

## Decision outcome

Chosen option: **`github` source with a pinned version**, because a project
then runs a released plugin, whatever the state of a working tree or of the
default branch between two releases.

The marketplace keeps the name `harness`, so `harness-sdlc@harness` stays
valid everywhere. The source is declared in `dotfiles/settings.json` and in
the three project settings templates, with no `ref`: the default branch is
read, and the version string decides when users move.

### Consequences

- Good: no absolute path in the settings; a machine needs no clone to load the
  plugin.
- Good: work in progress no longer affects the projects.
- Bad: shipping a change takes a version bump, a push,
  `claude plugin marketplace update harness` and
  `claude plugin update harness-sdlc@harness`, the last one in each project
  where the plugin is installed at project scope.
- Bad: a release that forgets the version bump reaches nobody.
- Follow-up: work in progress is tried with
  `claude --plugin-dir plugins/harness-sdlc`. Auto-update stays off; it can be
  turned on per marketplace in `/plugin`.

## Pros and cons of the options

### `github` source, pinned version

- Good: explicit releases; reproducible across machines.
- Bad: more steps to ship.

### `github` source, no version

- Good: nothing to bump.
- Bad: a broken commit on the default branch is live as soon as a machine
  refreshes the marketplace.

### `directory` source

- Good: edits apply to the next session with no command.
- Bad: every project runs the working tree of the clone; the path differs per
  machine and has to be generated into the settings.

## More information

The clone is still needed for `dotfiles/install.sh` and for the setup scripts
in `templates/`. The migration of an existing machine is described under
"Rollout" in docs/specs/quality-hooks/design.md.
