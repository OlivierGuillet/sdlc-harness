# 0002. Quality hooks live in the plugin and call a check script owned by the project

- Status: Accepted
- Date: 2026-12-28
- Deciders: repository owner
- Related: docs/specs/quality-hooks/design.md (REQ-quality-hooks-2.1 to 2.5, 3.1 to 3.9, 4.1 to 4.4), ADR 0001

## Context and problem statement

The harness enforces specs, ADRs and branches, but not the quality of the code.
Projects need their code formatted after each edit, and linted and tested at
the end of each turn and before each push. The tools differ per platform
(swift-format and SwiftLint, Spotless and detekt, npm scripts). The question
is where the Claude Code hooks that trigger them live, and how they know what
to run.

## Decision drivers

- The harness must work in any kind of project, not only iOS and Android.
- A fix to a hook should reach every project without editing each of them.
- CI, the hooks and a developer at the keyboard must run the same checks.
- Code is written by subagents, whose tool calls fire plugin hooks too.

## Considered options

1. Hooks in the plugin, calling `scripts/check.sh` when the project has one.
2. Hooks declared in each project's `.claude/settings.json`.
3. Hooks in the plugin that know each platform's tools.

## Decision outcome

Chosen option: **hooks in the plugin, calling a script the project owns**,
because the plugin then needs no knowledge of any platform, and the project
keeps one entry point that CI and people use as well.

The contract is `scripts/check.sh format [file…]`, `fast` and `full`, run from
the root of the checkout. The plugin calls `format` after each `Write` or
`Edit`, and `fast` on `Stop` and `SubagentStop`; it never calls `full`. A
project without the script, or without the `.harness` marker, sees no change.
The pre-push hook is a file of the project, not of the plugin, and calls the
same `fast`.

### Consequences

- Good: one implementation of the hooks, tested in this repository.
- Good: a web or Python project opts in by adding the script; nothing mobile
  is involved.
- Bad: the script name and its three modes are now a public contract. Changing
  them means changing every project.
- Bad: the plugin cannot check that a project's script honours the contract
  (for instance that `fast` modifies no file).
- Follow-up: the Copier template (steps 2 and 3) provides the script for
  Android and iOS; the README documents the contract for other projects.

## Pros and cons of the options

### Hooks in the plugin, calling a project script

- Good: platform-agnostic plugin; updates reach every project at once.
- Bad: two parts to keep compatible, the plugin and each project's script.

### Hooks in each project's settings

- Good: the project is self-contained and works without the plugin.
- Bad: duplicated per platform; a fix needs an update of every project;
  projects outside the mobile template get nothing.

### Platform knowledge in the plugin

- Good: nothing to add to a project.
- Bad: tool versions and options would be decided outside the project, and CI
  would need a second definition of the same checks.

## More information

When the fast check runs again, its time limit and the single report of a
failing state are design choices local to the feature; they are described in
docs/specs/quality-hooks/design.md.
