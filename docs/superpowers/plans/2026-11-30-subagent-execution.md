# Subagent-only execution Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** In a `.harness` project, code is written only by subagents, commits on `main`/`master` are refused, and commits on feature branches need no approval.

**Architecture:** Two new PreToolUse hooks in the `harness-sdlc` plugin (`require-subagent.sh` on file edits, `protect-main.sh` on Bash), both gated by `.harness` through `lib.sh`, plus aligned wording in the four workflow descriptions.

**Tech Stack:** bash, jq, git, plain bash test scripts in `tests/`.

**Spec:** `docs/superpowers/specs/2026-11-30-subagent-execution-design.md`

## Global Constraints

- Every hook sources `lib.sh` first and stays silent (exit 0, no output) without `.harness`.
- Deny through `deny_tool <reason>` from `lib.sh`; never exit non-zero to block.
- Everything in English; no machine-specific absolute paths in versioned files.
- Project paths contain spaces (`Save My Ink`): quote every path.
- Tests follow `tests/lib.sh`: one function per case, `run_case`, `fail`, `finish`.

## Review Focus

- A commit command where `git` appears inside a string, e.g. `echo "git commit"` or a commit message mentioning `main`: no false deny. Test in Task 2.
- A project directory that is not a git repository: `protect-main.sh` allows (exit 0, no output). Test in Task 2.
- `git -C "<dir with spaces>" commit` on a feature branch while the session cwd is on `main`: allowed. Test in Task 2.
- A subagent edit (`agent_id` present) of a code file: allowed; a main-session edit of `docs/adr/0001-x.md`: allowed. Test in Task 1.
- Hook ordering in `hooks.json`: the new deny does not hide `require-spec.sh`'s message when both apply (both run; Claude shows every deny reason). Checked by reading `hooks.json` in Task 1.

---

### Task 1: `require-subagent.sh`

**Files:**
- Create: `plugins/harness-sdlc/hooks/scripts/require-subagent.sh` (executable)
- Modify: `plugins/harness-sdlc/hooks/hooks.json` (add it to the `Write|Edit|MultiEdit|NotebookEdit` PreToolUse list, after `require-spec.sh`)
- Test: `tests/require-subagent.test.sh` (executable)

**Interfaces:**
- Consumes: `lib.sh` (`target_rel_path`, `is_code_file`, `input_field`, `deny_tool`).
- Produces: deny reason containing `subagent-driven-development`.

- [ ] **Step 1: Write the failing test.** Feed JSON on stdin with `CLAUDE_PROJECT_DIR="$p"`; read `.hookSpecificOutput.permissionDecision` with jq.
  - `denies_main_session_code_edit`: `.harness`, input `{"tool_name":"Edit","tool_input":{"file_path":"$p/App/Foo.swift"}}` → `deny`, reason contains `subagent-driven-development`.
  - `allows_subagent_code_edit`: same plus `"agent_id":"a1","agent_type":"general-purpose"` → empty stdout.
  - `allows_main_session_doc_edit`: `file_path` `$p/docs/adr/0001-x.md`, no `agent_id` → empty stdout.
  - `silent_without_harness`: no `.harness`, main-session Swift edit → empty stdout, exit 0.
- [ ] **Step 2: Run** `tests/require-subagent.test.sh`. Expected: `denies_main_session_code_edit` FAIL (script missing), others may fail the same way.
- [ ] **Step 3: Write the hook.** When the target is a code file and `input_field '.agent_id'` is empty, `deny_tool` with: harness: code in this project is written by subagents only; dispatch the task with superpowers:subagent-driven-development (one implementer subagent per task, then a reviewer subagent) instead of editing `<rel>` from the main session. Register it in `hooks.json`.
- [ ] **Step 4: Run** the test and `claude plugin validate plugins/harness-sdlc --strict`. Expected: all `ok`; validation passes.
- [ ] **Step 5: Commit** `git add` the three files; message `Refuse code edits from the main session in harness projects`.

### Task 2: `protect-main.sh`

**Files:**
- Create: `plugins/harness-sdlc/hooks/scripts/protect-main.sh` (executable)
- Modify: `plugins/harness-sdlc/hooks/hooks.json` (new PreToolUse entry, matcher `Bash`)
- Test: `tests/protect-main.test.sh` (executable)

**Interfaces:**
- Consumes: `lib.sh` (`input_field`, `deny_tool`, `ROOT`).
- Produces: deny reason containing `feature branch`.

- [ ] **Step 1: Write the failing test.** Each case: `git init -q -b main "$p"`, one empty commit (`git -c user.name=t -c user.email=t@t commit -q --allow-empty -m init`), `.harness`; input `{"tool_name":"Bash","tool_input":{"command":"..."},"cwd":"$p"}`.
  - `denies_commit_on_main`: `git commit -m x` → `deny`, reason contains `feature branch`.
  - `denies_commit_on_master`: repo initialised with `-b master` → `deny`.
  - `allows_commit_on_feature_branch`: `git -C "$p" switch -q -c feat/x`, `git commit -m x` → empty stdout.
  - `denies_cd_then_commit_on_main`: cwd is `$TMP_ROOT`, command `cd "$p" && git add -A && git commit -m x` → `deny`.
  - `allows_git_c_on_feature_branch`: cwd on a `main` checkout, command `git -C "<other repo with spaces, on feat/x>" commit -m x` → empty stdout.
  - `ignores_git_commit_inside_a_string`: `echo "git commit on main"` → empty stdout.
  - `allows_other_git_commands_on_main`: `git merge feat/x`, `git push` → empty stdout.
  - `allows_outside_a_git_repo`: no `git init`, `git commit -m x` → empty stdout, exit 0.
  - `silent_without_harness`: no `.harness`, on `main` → empty stdout.
- [ ] **Step 2: Run** `tests/protect-main.test.sh`. Expected: the `denies_*` cases FAIL.
- [ ] **Step 3: Write the hook.** Split `tool_input.command` on `&&`, `||`, `;` and newlines; track the directory from `cd <dir>` segments (start: `cwd` from input, else `ROOT`); a segment whose first word is `git` (after optional `-C <dir>` and `-c k=v` options) and whose subcommand is `commit` is checked with `git -C <dir> symbolic-ref --short -q HEAD`; deny on `main` or `master`. Split a segment into words with `xargs -n1 printf '%s\n'` (honours quotes, never evaluates the command; `eval` is forbidden); when `xargs` fails on unbalanced quotes, allow the command. Deny message: harness: no commits on `<branch>` in a harness project. Create a feature branch (`git switch -c feat/<name>`) or work in a worktree (superpowers:using-git-worktrees); `main` only receives merges the owner asks for.
- [ ] **Step 4: Run** the test and `claude plugin validate plugins/harness-sdlc --strict`. Expected: all `ok`; validation passes.
- [ ] **Step 5: Commit** the three files; message `Refuse commits on main and master in harness projects`.

### Task 3: Workflow wording

**Files:**
- Modify: `dotfiles/CLAUDE.md` (execution bullets, General section)
- Modify: `templates/project.CLAUDE.md` (Implementation and Review rows, Rules)
- Modify: `plugins/harness-sdlc/hooks/scripts/session-start.sh` (point 4, Blocking rules line)
- Modify: `README.md` (hook table, Execution table, layout listing if it names hook scripts)
- Modify: `plugins/harness-sdlc/.claude-plugin/plugin.json` (`version` → `0.2.0`)
- Test: `tests/workflow-docs.test.sh`, `tests/session-start.test.sh`

**Interfaces:**
- Consumes: hook names from Tasks 1 and 2.

- [ ] **Step 1: Write the failing tests.** In `workflow-docs.test.sh`, for each of `README.md`, `dotfiles/CLAUDE.md`, `templates/project.CLAUDE.md`: `no_executing_plans_<file>` (file does not contain `executing-plans`), `requires_subagents_<file>` (file contains `subagent-driven-development` and `main session`), `feature_branch_commits_<file>` (a line contains `feature branch` and `commit`). In `session-start.test.sh`: `context_names_subagent_execution` (context contains `subagent-driven-development` and not `executing-plans`) and `context_lists_new_blocking_rules` (contains `main session` and `main or master`).
- [ ] **Step 2: Run** both scripts. Expected: the new cases FAIL.
- [ ] **Step 3: Edit the files.**
  - Global rules, execution bullet: `writing-plans`, then `subagent-driven-development`: an implementer subagent per task, a reviewer subagent per task, and a fresh subagent for the whole-branch review. Never implement or review in the main session.
  - Global rules, General: keep "Never commit or push unless I ask" for other projects and add: In a `.harness` project, commits on a feature branch are allowed without asking (subagents commit each task); never commit on `main` or `master`; push and merge only when I ask.
  - Template: Implementation row → `test-driven-development` inside `subagent-driven-development` (implementer subagents commit on the feature branch); Review row → reviews dispatched to fresh subagents (`requesting-code-review`); Rules gains the commit rule above and "the main session plans and dispatches; it does not write code (a hook refuses it)".
  - Hook text point 4: replace `subagent-driven-development or executing-plans` with `subagent-driven-development (implementer and reviewer subagents; the main session does not write code)`; Blocking rules gains `code edits from the main session are refused; commits on main or master are refused`.
  - README: two hook table rows (`require-subagent.sh`, `protect-main.sh`, both **Blocks**), Execution table row updated, a sentence that the main session still edits docs, specs and ADRs.
- [ ] **Step 4: Run** `for t in tests/*.test.sh; do "$t" || echo "FAILED: $t"; done`. Expected: no `FAILED`.
- [ ] **Step 5: Commit**; message `Make subagent-driven development the only execution path`.

### Task 4: Live check (owner, after merge)

- [ ] **Step 1:** Start a new Claude session in Save My Ink (from `save-my-ink/`). Ask Claude to add a comment to any `.swift` file directly: expected deny from `require-subagent.sh`. Ask it to do the same through a subagent: expected success. If the direct edit passes, `agent_id` is present in the main session: report it, the hook needs another signal.
- [ ] **Step 2:** On `main`, ask for a commit: expected deny from `protect-main.sh`. In a subagent with `isolation: worktree`, a commit on its branch: expected success (checks the worktree `cwd`).
