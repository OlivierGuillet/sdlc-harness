# Subagent-only execution and feature-branch commits

## Intent

In a harness project, implementation and review must be done by subagents,
never by the main session, and those subagents must be able to commit their
work on a feature branch without asking. The main session plans, dispatches and
talks to the owner; `main` only receives merges the owner asked for.

## Goals

- Code in a `.harness` project is written by subagents only, enforced by a hook.
- Commits on `main` or `master` are refused in a `.harness` project, enforced by a hook.
- Commits on any other branch are allowed without asking in a `.harness` project.
- Task reviews and the whole-branch review are done by fresh subagents.
- The four workflow descriptions (global rules, project template, README,
  SessionStart text) say the same thing.

## Non-goals

- Enforcing that reviews are done by subagents (no hook can see that); it stays a written rule.
- Blocking `git push` or `git merge` by hook; they stay "only when the owner asks".
- Changing the commit rule outside `.harness` projects.

## Approaches

- A. Written rules only. Rejected: not enforced.
- B. Rules plus a hook refusing commits on `main`/`master`. Not enough: the
  main session could still write code.
- C. B plus a hook refusing code edits from the main session (chosen by the owner).

## Design

- `hooks/scripts/require-subagent.sh`, PreToolUse on `Write|Edit|MultiEdit|NotebookEdit`:
  in a `.harness` project, when the target is a code file (`is_code_file`) and the
  hook input has no `agent_id`, deny with a message pointing to
  `superpowers:subagent-driven-development`. Docs, specs, ADRs and build
  manifests stay editable by the main session. No bypass: a one-line fix also
  goes through a subagent.
- `hooks/scripts/protect-main.sh`, PreToolUse on `Bash`: in a `.harness`
  project, when `tool_input.command` runs `git commit` (also `git -C <dir> commit`
  and `cd <dir> && git commit`), resolve the branch in that directory (default:
  the hook input `cwd`, else the project root) and deny when it is `main` or
  `master`. Detached HEAD and other branches are allowed.
- Written rules: `executing-plans` is dropped everywhere; implementation is
  `subagent-driven-development`; reviews are dispatched to fresh subagents. The
  global commit rule gains: "In a `.harness` project, commits on a feature branch
  are allowed without asking; never commit on `main` or `master`; push and merge
  only when I ask."
- Tests: plain bash tests for both hooks, `workflow-docs.test.sh` extended.

## Unverified assumptions

The hooks documentation says `agent_id` identifies the subagent a hook fires
in, but does not say the field is absent in the main session, nor which `cwd`
a hook gets inside an `isolation: worktree` subagent. Both are checked in a
fresh Claude session after installation. If `agent_id` turns out to be present
in the main session, `require-subagent.sh` lets edits through (fails open)
until it is fixed.

## Left to the builder

Exact deny messages; how far the `git commit` detection goes beyond the forms above.
