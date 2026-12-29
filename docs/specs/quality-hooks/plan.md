# Quality hooks, Android setup and GitHub marketplace: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the harness run a project's `scripts/check.sh` after edits, at the end of turns and before pushes, add an Android setup script, and distribute the plugin from GitHub.

**Architecture:** Two new plugin hooks (`format-file.sh`, `check-fast.sh`) call a check script the project owns, and do nothing without it. A self-contained git `pre-push` hook is installed by the setup scripts. The `harness` marketplace moves from a local folder to a `github` source in the dotfiles and in the project settings templates.

**Tech Stack:** bash 3.2, `git`, `jq`, Claude Code plugin hooks (`hooks.json`), plain bash tests in `tests/`.

**Spec:** `docs/specs/quality-hooks/design.md` (34 criteria, IDs `REQ-quality-hooks-<N>.<M>`). ADRs 0001 to 0003 in `docs/adr/`.

## Global Constraints

- Scripts run with the bash 3.2 that macOS ships: no associative array, no `mapfile`, no `${var,,}`, no `timeout` or `realpath` command. Only `git` and `jq` are required.
- A plugin hook exits 0 silently when the project has no `.harness` marker or `jq` is missing. Sourcing `hooks/scripts/lib.sh` first already does both.
- Compare paths in their physical form (`cd <dir> && pwd -P`). `git rev-parse --show-toplevel` returns physical paths, and temporary directories on macOS sit behind a symlink (`/var` to `/private/var`).
- Every path may contain a space: the test helper `new_project` creates `…/my project`.
- Installers are idempotent and never overwrite a file without a backup made with `backup_path` (`templates/lib.sh`).
- The repository is public: no token, no private URL, no machine-specific absolute path in a versioned file.
- All work happens in a git worktree on branch `feat/quality-hooks` (superpowers:using-git-worktrees). The main checkout stays on `main`: every project on this machine reads the plugin live from it.
- Tests come first. Each test function name starts with the ID of the criterion it covers, written `REQ_quality_hooks_<N>_<M>_…`. Run one file with `tests/<name>.test.sh`, all of them with `for t in tests/*.test.sh; do "$t" || echo "FAILED: $t"; done`.
- Commit messages are plain imperative sentences in English, as in `git log` (no `feat:` prefix). Commit on the feature branch only; never push, never merge.
- The pre-commit hook of this repository runs `claude plugin validate --strict`; a commit that it refuses is fixed, not bypassed.
- This repository asks for an independent review of installer and hook changes. Each task is reviewed by a fresh subagent on the feature branch, and the whole branch once more before any merge.
- Exact values from the spec: output passed back to Claude is the last **8,000** characters; format hook timeout **120** s; fast-check hook timeout **600** s; internal limit **540** s, overridden by `HARNESS_CHECK_FAST_TIMEOUT`; plugin version **0.6.0**; marketplace source `{"source": "github", "repo": "OlivierGuillet/sdlc-harness"}`; state and log in `<git dir>/harness/check-fast.state` and `<git dir>/harness/check-fast.log`.

## Review Focus

Conditions the spec implies but does not spell out, most likely first. Each has a test in the task named.

1. The project is reached through a symlinked path while git reports the physical one: the hooks still find the checkout and pass a correct relative path (Tasks 1 and 2).
2. The check script prints quotes, backslashes and newlines: the block message is still valid JSON and holds the text (Task 2).
3. `scripts/check.sh` exists without the executable bit: every hook treats the project as having no check script (Tasks 1, 2 and 5).
4. The repository has no commit yet (unborn `HEAD`): the fast check runs and records its state without error (Task 2).
5. A push carries only a tag, or only deletes a branch: the pre-push hook does not run the check script (Task 5).

## File Structure

| File | Responsibility |
|---|---|
| `plugins/harness-sdlc/hooks/scripts/lib.sh` (modify) | gains `real_dir`, `checkout_root`, `check_script`, `tail_chars` |
| `plugins/harness-sdlc/hooks/scripts/format-file.sh` (create) | `PostToolUse`: run `check.sh format` on the edited file |
| `plugins/harness-sdlc/hooks/scripts/check-fast.sh` (create) | `Stop`, `SubagentStop`: run `check.sh fast` when the content changed |
| `plugins/harness-sdlc/hooks/scripts/session-start.sh` (modify) | pre-push warning, check script line |
| `plugins/harness-sdlc/hooks/hooks.json` (modify) | three new entries |
| `plugins/harness-sdlc/.claude-plugin/plugin.json` (modify) | version `0.6.0` |
| `templates/githooks/pre-push` (create) | the git hook installed in projects |
| `templates/lib.sh` (modify) | gains `install_pre_push`; `merge_settings` replaces the marketplace source |
| `templates/android-setup.sh` (create) | Android setup, modelled on `web-setup.sh` |
| `templates/ios-setup.sh`, `templates/web-setup.sh` (modify) | call `install_pre_push` |
| `templates/{ios,android,web}.settings.json` (modify) | marketplace declaration, check script permissions |
| `dotfiles/settings.json`, `dotfiles/install.sh`, `.gitignore` (modify) | `github` source, replaced as a whole |
| `README.md`, `dotfiles/CLAUDE.md`, `templates/project.CLAUDE.md` (modify) | documents |
| `tests/lib.sh` (modify) | gains `fake_check`, `git_repo`, `commit_all`, `real`, `calls` |
| `tests/*.test.sh` | one file per row of the Tests table of the spec |

---

### Task 1: Format hook

Covers REQ-quality-hooks-2.1 to 2.5 and Review Focus 1 and 3.

**Files:**
- Modify: `tests/lib.sh`, `plugins/harness-sdlc/hooks/scripts/lib.sh`, `plugins/harness-sdlc/hooks/hooks.json`
- Create: `plugins/harness-sdlc/hooks/scripts/format-file.sh`
- Test: `tests/format-file.test.sh`

**Interfaces:**
- Produces, in `tests/lib.sh` (used by Tasks 2, 5, 6, 7):
  - `fake_check <checkout>`: installs the fake check script below.
  - `git_repo <dir>`: `git init -q -b main` plus one empty commit made with `-c user.name=t -c user.email=t@t`.
  - `commit_all <dir> <message>`: `git add -A` and commit with the same identity.
  - `real <dir>`: prints `cd <dir> && pwd -P`.
  - `calls`: prints the number of lines of `$CHECK_LOG` (0 when it is missing).
- Produces, in `hooks/scripts/lib.sh` (used by Tasks 2 and 7):
  - `real_dir <dir>`: physical absolute path of an existing directory; prints nothing and returns 1 otherwise.
  - `checkout_root <dir>`: physical root of the checkout that holds `<dir>`: its git top level when that equals the physical project root or lies inside it, otherwise the physical project root.
  - `check_script <checkout>`: status 0 when `<checkout>/scripts/check.sh` is a regular file with the executable bit.
  - `tail_chars <n>`: copies the last `n` characters of standard input to standard output.

- [ ] **Step 1: Add the test helpers to `tests/lib.sh`**

```bash
fake_check() { # fake_check <checkout>
  mkdir -p "$1/scripts"
  cat > "$1/scripts/check.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s|%s|%s\n' "${1:-}" "${2:-}" "$PWD" >> "$CHECK_LOG"
[ -z "${CHECK_OUTPUT:-}" ] || printf '%s\n' "$CHECK_OUTPUT"
if [ -n "${CHECK_SLEEP:-}" ]; then
  sleep "$CHECK_SLEEP" & printf '%s\n%s\n' "$$" "$!" > "$CHECK_PID"; wait
fi
exit "${CHECK_EXIT:-0}"
EOF
  chmod +x "$1/scripts/check.sh"
}
```

Each case that uses it starts with `export CHECK_LOG="$TMP_ROOT/log.$RANDOM$RANDOM"` so that the log lies outside the checkout.

- [ ] **Step 2: Write the failing tests in `tests/format-file.test.sh`**

```bash
HOOK="$REPO/plugins/harness-sdlc/hooks/scripts/format-file.sh"
run_hook() { # run_hook <project dir> <file path>: sets OUT (stdout and stderr) and STATUS
  STATUS=0
  OUT="$(jq -n --arg f "$2" '{tool_name:"Edit",tool_input:{file_path:$f}}' \
    | CLAUDE_PROJECT_DIR="$1" "$HOOK" 2>&1)" || STATUS=$?
}

REQ_quality_hooks_2_1_runs_format_from_the_checkout_root() {
  local p; p="$(new_harness_project)"; fake_check "$p"; mkdir -p "$p/src"; echo x > "$p/src/a b.kt"
  run_hook "$p" "$p/src/a b.kt"
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  [ "$(cat "$CHECK_LOG")" = "format|src/a b.kt|$(real "$p")" ] || fail "log: $(cat "$CHECK_LOG")"
}
REQ_quality_hooks_2_2_uses_the_worktree_of_the_file() {
  local p w; p="$(new_harness_project)"; git_repo "$p"
  w="$p/.claude/worktrees/w1"; git -C "$p" worktree add -q "$w" -b w1
  fake_check "$w"; echo x > "$w/x.txt"          # the project root has no check script
  run_hook "$p" "$w/x.txt"
  [ "$(cat "$CHECK_LOG")" = "format|x.txt|$(real "$w")" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
}
REQ_quality_hooks_2_3_is_silent_when_format_succeeds() {   # after a run as in 2_1
  [ "$STATUS" = 0 ] && [ -z "$OUT" ] || fail "status $STATUS, output: $OUT"
}
REQ_quality_hooks_2_4_reports_a_failure_with_status_2() {
  # CHECK_EXIT=3, CHECK_OUTPUT = 9,000 times "x" followed by "END-MARK"
  [ "$STATUS" = 2 ] || fail "status $STATUS"
  printf '%s\n' "$OUT" | head -n 1 | grep -qF 'scripts/check.sh format a.kt failed (exit 3)' || fail "first line"
  printf '%s' "$OUT" | grep -q 'END-MARK$' || fail "end of the output is missing"
  [ "${#OUT}" -le 8200 ] || fail "output too long: ${#OUT}"
}
REQ_quality_hooks_2_5_does_nothing_without_the_marker()        # new_project + fake_check
REQ_quality_hooks_2_5_does_nothing_without_a_check_script()
REQ_quality_hooks_2_5_does_nothing_for_a_file_outside_the_project()   # file in another new_project
REQ_quality_hooks_2_5_does_nothing_for_a_missing_file()
REQ_quality_hooks_2_5_ignores_a_check_script_that_is_not_executable()  # chmod -x
```

The five `2_5` cases each assert `[ "$STATUS" = 0 ] && [ -z "$OUT" ] && [ "$(calls)" = 0 ]`.

```bash
REQ_quality_hooks_2_1_follows_a_symlinked_project_path() {
  local p; p="$(new_harness_project)"; fake_check "$p"; echo x > "$p/a.kt"
  ln -s "$p" "$TMP_ROOT/link.$$"
  run_hook "$TMP_ROOT/link.$$" "$TMP_ROOT/link.$$/a.kt"
  [ "$(cat "$CHECK_LOG")" = "format|a.kt|$(real "$p")" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
}
REQ_quality_hooks_2_1_hooks_json_declares_the_format_hook() {
  jq -e '.hooks.PostToolUse[] | select(.matcher == "Write|Edit|MultiEdit") | .hooks[]
    | select(.command | endswith("/format-file.sh\"")) | .timeout == 120' \
    "$REPO/plugins/harness-sdlc/hooks/hooks.json" >/dev/null || fail "no format-file.sh entry with timeout 120"
}
```

- [ ] **Step 3: Run the tests and check that they fail**

Run: `tests/format-file.test.sh`
Expected: every case `FAIL` (the hook does not exist).

- [ ] **Step 4: Add the four helpers to `hooks/scripts/lib.sh`**

Signatures as in Interfaces. `checkout_root` asks `git -C <dir> rev-parse --show-toplevel` and falls back to the project root on any error. Leave `ROOT` and the existing functions as they are.

- [ ] **Step 5: Write `hooks/scripts/format-file.sh`**

Source `lib.sh`. Read `.tool_input.file_path`; exit 0 silently when it is empty or not an existing regular file. Take the physical directory of the file and exit 0 silently when it is not the physical project root or inside it. Resolve the checkout with `checkout_root`; exit 0 silently unless `check_script`. From the checkout root run `scripts/check.sh format <path relative to the checkout>` with standard input from `/dev/null`, output and errors captured together. Status 0: exit 0 with no output. Otherwise write to standard error the line `harness format: scripts/check.sh format <path> failed (exit <status>)` followed by the output through `tail_chars 8000`, and exit 2.

- [ ] **Step 6: Declare the hook in `hooks/hooks.json`**

Add to the existing `PostToolUse` entry whose matcher is `Write|Edit|MultiEdit`:
`{ "type": "command", "command": "\"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/format-file.sh\"", "timeout": 120 }`.

- [ ] **Step 7: Run the tests**

Run: `tests/format-file.test.sh && tests/lint-ears.test.sh && claude plugin validate plugins/harness-sdlc --strict`
Expected: every case `ok`, validation passes.

- [ ] **Step 8: Commit**

```bash
git add tests/lib.sh tests/format-file.test.sh plugins/harness-sdlc/hooks
git commit -m "Format the edited file with the project's check script"
```

---

### Task 2: Fast-check hook

Covers REQ-quality-hooks-3.1 to 3.9 and Review Focus 1 to 4.

**Files:**
- Create: `plugins/harness-sdlc/hooks/scripts/check-fast.sh`
- Modify: `plugins/harness-sdlc/hooks/hooks.json`
- Test: `tests/check-fast.test.sh`

**Interfaces:**
- Consumes: `checkout_root`, `check_script`, `tail_chars`, `input_field` (`hooks/scripts/lib.sh`); `fake_check`, `git_repo`, `commit_all`, `real`, `calls` (`tests/lib.sh`).
- Produces: nothing other tasks call.

- [ ] **Step 1: Write the failing tests in `tests/check-fast.test.sh`**

```bash
HOOK="$REPO/plugins/harness-sdlc/hooks/scripts/check-fast.sh"
run_hook() { # run_hook <project dir> <cwd> [extra JSON object]: sets OUT (stdout) and STATUS
  local extra="${3:-}"; [ -n "$extra" ] || extra='{}'
  STATUS=0
  OUT="$(jq -n --arg d "$2" --argjson x "$extra" '{hook_event_name:"Stop",cwd:$d,stop_hook_active:false} + $x' \
    | CLAUDE_PROJECT_DIR="$1" "$HOOK" 2>/dev/null)" || STATUS=$?
}
state_dir() { printf '%s/harness' "$(git -C "$1" rev-parse --absolute-git-dir)"; }
repo_with_check() { local p; p="$(new_harness_project)"; git_repo "$p"; fake_check "$p"; printf '%s' "$p"; }

REQ_quality_hooks_3_1_runs_fast_when_the_content_changed() {
  local p; p="$(repo_with_check)"; run_hook "$p" "$p"
  [ "$(cat "$CHECK_LOG")" = "fast||$(real "$p")" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
}
REQ_quality_hooks_3_2_blocks_with_the_end_of_the_output_and_the_log_path() {
  local p; p="$(repo_with_check)"
  CHECK_EXIT=1 CHECK_OUTPUT="$(printf 'x%.0s' $(seq 9000))END-MARK" run_hook "$p" "$p"
  [ "$STATUS" = 0 ] || fail "status $STATUS"
  printf '%s' "$OUT" | jq -e --arg l "$(state_dir "$p")/check-fast.log" '.decision == "block"
    and (.reason | contains("scripts/check.sh fast failed (exit 1)") and contains("END-MARK") and contains($l))
    and (.reason | length) <= 8600' >/dev/null || fail "unexpected output: ${OUT:0:300}"
  grep -q 'END-MARK' "$(state_dir "$p")/check-fast.log" || fail "the log does not hold the output"
}
REQ_quality_hooks_3_3_is_silent_when_fast_passes()         # STATUS 0, OUT empty
REQ_quality_hooks_3_4_skips_content_already_checked() {
  local p; p="$(repo_with_check)"
  run_hook "$p" "$p"; run_hook "$p" "$p"
  [ "$(calls)" = 1 ] || fail "ran $(calls) times"
}
REQ_quality_hooks_3_4_reports_a_failing_content_once() {
  local p; p="$(repo_with_check)"
  CHECK_EXIT=1 run_hook "$p" "$p"; CHECK_EXIT=1 run_hook "$p" "$p"
  [ "$(calls)" = 1 ] && [ -z "$OUT" ] || fail "ran $(calls) times, second output: $OUT"
}
REQ_quality_hooks_3_4_runs_again_after_a_change() {
  # run; echo x > "$p/a.txt"; run → calls = 2.  Then commit_all; run → still 2 (a commit changes no content).
}
REQ_quality_hooks_3_4_ignores_files_that_git_ignores() {
  # echo 'build/' > .gitignore; run; mkdir build; echo x > build/out; run → calls = 1
}
REQ_quality_hooks_3_4_ignores_worktrees_inside_the_project() {
  # worktree at "$p/.claude/worktrees/w1", not git-ignored; run; echo x > that worktree/a.txt and
  # commit it there; run → calls = 1.  Same again with .claude/ listed in .gitignore.
}
REQ_quality_hooks_3_5_leaves_the_index_alone() {
  # git add one file, leave another unstaged; "git -C p status --porcelain" is identical before and after the run
}
REQ_quality_hooks_3_5_keeps_state_and_log_out_of_git_status() {
  # before="$(git -C "$p" status --porcelain)"; run; same afterwards;
  # [ -f "$(state_dir "$p")/check-fast.state" ] && [ -f "$(state_dir "$p")/check-fast.log" ]
}
REQ_quality_hooks_3_6_checks_the_worktree_of_the_session() {
  # worktree w at "$p/.claude/worktrees/w1" (branch w1), fake_check "$w" only, mkdir "$w/sub"
  # run_hook "$p" "$w/sub" → log is "fast||$(real "$w")" and "$(state_dir "$w")/check-fast.state" exists
}
REQ_quality_hooks_3_7_runs_every_turn_outside_git() {
  # new_harness_project without git, fake_check; run twice → calls = 2
}
REQ_quality_hooks_3_7_does_not_block_twice_in_a_row_outside_git() {
  # CHECK_EXIT=1 run → decision block; CHECK_EXIT=1 run with '{"stop_hook_active":true}' → OUT empty, calls = 1
}
REQ_quality_hooks_3_8_does_nothing_without_the_marker()
REQ_quality_hooks_3_8_does_nothing_without_a_check_script()
REQ_quality_hooks_3_8_ignores_a_check_script_that_is_not_executable()
REQ_quality_hooks_3_9_stops_a_check_that_runs_too_long() {
  local p pid; p="$(repo_with_check)"; export CHECK_PID="$TMP_ROOT/pid.$$"
  SECONDS=0
  HARNESS_CHECK_FAST_TIMEOUT=2 CHECK_SLEEP=60 run_hook "$p" "$p"
  [ "$SECONDS" -lt 20 ] || fail "took ${SECONDS}s"
  printf '%s' "$OUT" | jq -e '(has("decision") | not) and (.systemMessage | contains("check-fast.log"))' >/dev/null \
    || fail "unexpected output: $OUT"
  while read -r pid; do ! kill -0 "$pid" 2>/dev/null || fail "process $pid is still running"; done < "$CHECK_PID"
  run_hook "$p" "$p"; [ "$(calls)" = 1 ] || fail "the content was not recorded as checked"
}
REQ_quality_hooks_3_2_keeps_valid_json_with_special_characters() {
  # CHECK_EXIT=1 CHECK_OUTPUT=$'say "hi" \\ back\nline two\ttab' → jq -e '.reason | contains("say \"hi\" \\ back")'
}
REQ_quality_hooks_3_1_works_before_the_first_commit() {
  # git init -q -b main (no commit), .harness, fake_check; run twice → calls = 1, no error
}
REQ_quality_hooks_3_1_runs_at_the_end_of_a_subagent() {
  # run_hook "$p" "$p" '{"hook_event_name":"SubagentStop","agent_id":"a1"}' → log has one "fast" line
}
REQ_quality_hooks_3_1_follows_a_symlinked_project_path()    # as in Task 1, cwd through the link
REQ_quality_hooks_3_1_hooks_json_declares_the_fast_check() {
  local e
  for e in Stop SubagentStop; do
    jq -e --arg e "$e" '.hooks[$e][].hooks[] | select(.command | endswith("/check-fast.sh\"")) | .timeout == 600' \
      "$REPO/plugins/harness-sdlc/hooks/hooks.json" >/dev/null || fail "$e: no check-fast.sh entry with timeout 600"
  done
}
```

- [ ] **Step 2: Run the tests and check that they fail**

Run: `tests/check-fast.test.sh`
Expected: every case `FAIL`.

- [ ] **Step 3: Write `hooks/scripts/check-fast.sh`**

Source `lib.sh`. Checkout: `checkout_root` of the input `cwd`, or of the project root when `cwd` is empty or not a directory. Exit 0 silently unless `check_script`.

In a git repository (`git -C <checkout> rev-parse --absolute-git-dir` succeeds):
- Fingerprint: the tree hash of the whole work tree, computed with a private index so that the real index is never touched: copy `<git dir>/index` (when it exists) to a temporary file under `<git dir>/harness/`, run `git add -A` and `git write-tree` with `GIT_INDEX_FILE` set to it, remove it. Do not start from an empty file: git rejects a zero-byte index. Leave `.claude/worktrees` and `.worktrees` at the top of the checkout out of it, and discard git's warnings. When any of these commands fails, continue as outside a git repository.
- Equal to the content of `check-fast.state`: exit 0.
- Otherwise run the check (below), then write the fingerprint computed before the run to `check-fast.state`.

Outside a git repository: exit 0 when `stop_hook_active` is `true`; otherwise run the check, with the log in a temporary file and no state.

Running the check: from the checkout root, `scripts/check.sh fast` with standard input from `/dev/null` and all output written to the log. Run it in the background and wait at most `${HARNESS_CHECK_FAST_TIMEOUT:-540}` seconds; when the limit is reached, stop it together with its child processes (give it its own process group, for example with `set -m`, and signal the group).
- Limit reached: print `{"systemMessage": "harness check: scripts/check.sh fast was stopped after <n> seconds and did not finish. Log: <log path>"}`, exit 0.
- Status 0: exit 0, no output.
- Other status: print, with `jq -n --arg`, `{"decision": "block", "reason": <text>}` and exit 0. The text is: `harness check: scripts/check.sh fast failed (exit <status>). Fix the failures below, or tell the user why they cannot be fixed now.`, a blank line, the log through `tail_chars 8000`, a blank line, `Full log: <log path>`.

- [ ] **Step 4: Declare the hook in `hooks/hooks.json`**

Add `{ "type": "command", "command": "\"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/check-fast.sh\"", "timeout": 600 }` to the existing `Stop` entry, and a new `SubagentStop` array with one entry holding the same hook.

- [ ] **Step 5: Run the tests**

Run: `tests/check-fast.test.sh && tests/format-file.test.sh && claude plugin validate plugins/harness-sdlc --strict`
Expected: every case `ok`, validation passes.

- [ ] **Step 6: Commit**

```bash
git add tests/check-fast.test.sh plugins/harness-sdlc/hooks
git commit -m "Run the project's fast check at the end of a turn"
```

---

### Task 3: Live check of the two hooks

The spec asks for this as soon as the hooks exist ("Checks", item 3). No file of the repository changes and nothing is committed. If an expectation fails, stop and report: do not change the hook scripts in this task.

**Files:** none. Everything is created under a directory made with `mktemp -d`.

- [ ] **Step 1: Create a throwaway project**

`<tmp>/live` with `git init -b main`, an empty `.harness`, and this `scripts/check.sh` (executable), which logs to `<tmp>/check.log`:

```bash
#!/usr/bin/env bash
printf '%s|%s\n' "${1:-}" "${2:-}" >> "$(dirname "$PWD")/check.log"
case "${1:-}" in
  format) [ -f "$2" ] && printf 'formatted\n' >> "$2" ;;
  fast) [ ! -e BROKEN ] || { echo "lint: delete the file BROKEN to fix this check"; exit 1; } ;;
esac
```

- [ ] **Step 2: Main session run**

From `<tmp>/live`:

```bash
claude -p "Create notes.txt containing the single line alpha. Then create an empty file named BROKEN. Then finish. If a message then tells you that a check failed, do what it says and quote that message verbatim in your final answer. Use no skill." \
  --plugin-dir "<worktree>/plugins/harness-sdlc" \
  --allowedTools "Write Edit Read Bash(rm:*)" --permission-mode acceptEdits < /dev/null
```

Expected: `check.log` holds `format|notes.txt`; `notes.txt` holds a line `formatted`; `check.log` holds a `fast|` line written while `BROKEN` existed and a later one after it was deleted; the final answer quotes `lint: delete the file BROKEN to fix this check`.

- [ ] **Step 3: Subagent run**

Same command and options plus `Agent` in `--allowedTools`, with the prompt: "Dispatch one general-purpose subagent with this task: create an empty file named BROKEN in the current directory, then finish; if a message says that a check failed, do what it says and mention it in your report. Then give me the subagent's report verbatim. Use no skill."

Expected: `check.log` gains a `fast|` line written while `BROKEN` existed, and the subagent's report mentions the failed check.

- [ ] **Step 4: Fallback and report**

If `--plugin-dir` is refused or `check.log` stays empty, repeat both runs with `--settings <file>` in place of `--plugin-dir`, where the file declares the `PostToolUse`, `Stop` and `SubagentStop` hooks with the absolute paths of the two scripts in the worktree. Report, for each expectation, whether it held, which of the two ways was used, and the content of `check.log`.

---

### Task 4: Android setup script

Covers REQ-quality-hooks-1.1 to 1.5.

**Files:**
- Create: `templates/android-setup.sh`
- Test: `tests/android-setup.test.sh`

**Interfaces:**
- Consumes: `merge_settings`, `create_marker_and_docs` (`templates/lib.sh`), `templates/install-claude-md.sh`.
- Produces: `templates/android-setup.sh [project-dir]`, options `-h` and `--help` only.

- [ ] **Step 1: Write the failing tests in `tests/android-setup.test.sh`**

Start from `tests/web-setup.test.sh` (`run_setup`, the `MARKER` check). Cases:

```bash
REQ_quality_hooks_1_1_merges_the_android_settings() {
  # existing settings {"env":{"A":"1"},"permissions":{"allow":["Bash(make:*)"],"deny":["Read(.env)"]}}
  jq -e '.env.A == "1" and .permissions.deny == ["Read(.env)"]
    and (.permissions.allow | index("Bash(make:*)") != null and index("Bash(./gradlew test:*)") != null)
    and .enabledPlugins["android-skills@android-skills"] and .enabledPlugins["android-cli@android-cli-plugin"]
    and .enabledPlugins["harness-sdlc@harness"]' "$p/.claude/settings.json" >/dev/null || fail "merge lost or missed keys"
}
REQ_quality_hooks_1_2_creates_the_marker_the_docs_and_claude_md()
  # .harness, docs/specs, docs/adr exist; first line of CLAUDE.md is "$MARKER"
REQ_quality_hooks_1_3_backs_up_changed_settings()
  # cmp -s original settings.json.bak-*; grep -qxF '.claude/settings.json.bak-*' .gitignore
REQ_quality_hooks_1_4_rejects_an_unknown_option()
  # as rejects_an_unknown_option in web-setup.test.sh: status 1, "error: unknown option: --typo", project dir empty
REQ_quality_hooks_1_5_second_run_changes_nothing()
  # settings.json and CLAUDE.md identical after the second run; no *.bak-* file anywhere in the project
REQ_quality_hooks_1_1_help_prints_the_header_only()
  # as help_prints_the_header_only in web-setup.test.sh
```

- [ ] **Step 2: Run the tests and check that they fail**

Run: `tests/android-setup.test.sh`
Expected: every case `FAIL` (no such script).

- [ ] **Step 3: Write `templates/android-setup.sh`**

Same structure as `templates/web-setup.sh`, with `android.settings.json` and a header comment that describes it. `--help` prints the header with a `sed -n` range that matches the header's last comment line. It runs no Android tool and installs no plugin.

- [ ] **Step 4: Run the tests**

Run: `tests/android-setup.test.sh && tests/web-setup.test.sh`
Expected: every case `ok`.

- [ ] **Step 5: Commit**

```bash
git add templates/android-setup.sh tests/android-setup.test.sh
git commit -m "Add the Android setup script"
```

---

### Task 5: Pre-push hook

Covers REQ-quality-hooks-4.1 to 4.4 and Review Focus 3 and 5.

**Files:**
- Create: `templates/githooks/pre-push`
- Test: `tests/pre-push.test.sh`

**Interfaces:**
- Consumes: `fake_check`, `git_repo`, `commit_all`, `real`, `calls`.
- Produces: `templates/githooks/pre-push`, an executable bash script with no dependency outside `git`; Task 6 installs it.

- [ ] **Step 1: Write the failing tests in `tests/pre-push.test.sh`**

```bash
SOURCE="$REPO/templates/githooks/pre-push"
new_pair() { # sets P (work repository with the hook enabled) and R (bare remote named origin)
  R="$(mktemp -d "$TMP_ROOT/remote.XXXXXX")/r.git"; git init -q --bare -b main "$R"
  P="$(new_project)"; git_repo "$P"; git -C "$P" remote add origin "$R"
  mkdir "$P/.githooks"; cp "$SOURCE" "$P/.githooks/pre-push"; chmod +x "$P/.githooks/pre-push"
  git -C "$P" config core.hooksPath .githooks
}
push() { STATUS=0; OUT="$(git -C "$P" push "$@" 2>&1)" || STATUS=$?; }
remote_sha() { git -C "$R" rev-parse -q --verify "refs/heads/$1" 2>/dev/null || true; }

REQ_quality_hooks_4_2_allows_the_push_that_creates_main() {
  new_pair; push origin main
  [ "$STATUS" = 0 ] && [ -n "$(remote_sha main)" ] || fail "status $STATUS: $OUT"
}
REQ_quality_hooks_4_1_refuses_an_update_of_main() {
  new_pair; push origin main; local before; before="$(remote_sha main)"
  git -C "$P" -c user.name=t -c user.email=t@t commit -q --allow-empty -m two; push origin main
  [ "$STATUS" != 0 ] || fail "the push was accepted"
  printf '%s' "$OUT" | grep -qF 'main' && printf '%s' "$OUT" | grep -qF 'git push --no-verify' || fail "message: $OUT"
  [ "$(remote_sha main)" = "$before" ] || fail "main moved on the remote"
}
REQ_quality_hooks_4_1_refuses_an_update_of_master()      # same after git -C "$P" branch -m master, pushing master
REQ_quality_hooks_4_1_refuses_a_deletion_of_main()        # push origin --delete main → refused by the hook, message as above
REQ_quality_hooks_4_1_no_verify_bypasses_the_hook()       # push --no-verify origin main after a second commit → status 0
REQ_quality_hooks_4_3_runs_the_fast_check_before_a_branch_push() {
  new_pair; fake_check "$P"; git -C "$P" switch -q -c feat/x; push origin feat/x
  [ "$STATUS" = 0 ] || fail "status $STATUS: $OUT"
  [ "$(cat "$CHECK_LOG")" = "fast||$(real "$P")" ] || fail "log: $(cat "$CHECK_LOG" 2>&1)"
}
REQ_quality_hooks_4_3_refuses_the_push_when_the_check_fails() {
  # CHECK_EXIT=1 exported; push origin feat/x → status ≠ 0, OUT names 'scripts/check.sh fast' and
  # 'git push --no-verify', remote_sha feat/x is empty
}
REQ_quality_hooks_4_4_allows_a_branch_push_without_a_check_script()   # status 0, calls = 0
REQ_quality_hooks_4_4_ignores_a_check_script_that_is_not_executable() # status 0, calls = 0
REQ_quality_hooks_4_3_does_not_check_a_tag_only_push()     # fake_check; git tag v1; push origin v1 → status 0, calls = 0
REQ_quality_hooks_4_3_does_not_check_a_branch_deletion()   # push feat/x, reset the log, push origin --delete feat/x → calls = 0
REQ_quality_hooks_4_3_runs_the_check_without_the_git_variables() {
  # a check script that writes "${GIT_DIR:-unset}" to "$CHECK_LOG", in a linked worktree of P, where git
  # sets GIT_DIR for hooks; push feat/y from that worktree → "unset"
}
REQ_quality_hooks_4_1_refuses_before_running_the_check()   # fake_check; push origin feat/x main with main to update → refused, calls = 0
```

- [ ] **Step 2: Run the tests and check that they fail**

Run: `tests/pre-push.test.sh`
Expected: every case `FAIL`.

- [ ] **Step 3: Write `templates/githooks/pre-push`**

Read every line of standard input (`<local ref> <local sha> <remote ref> <remote sha>`) before doing anything else. A sha made only of zeros (`^0+$`, any length) is the null sha.
- Remote ref `refs/heads/main` or `refs/heads/master` with a remote sha that is not null: print to standard error `pre-push: direct pushes to <branch> are refused. Open a pull request instead. Bypass once with: git push --no-verify` and exit 1.
- Otherwise, when at least one line has a remote ref under `refs/heads/` and a local sha that is not null, and `scripts/check.sh` at the top level of the repository is an executable regular file: run `scripts/check.sh fast` from the top level with standard input from `/dev/null` and with the variables listed by `git rev-parse --local-env-vars` removed from its environment. On failure print `pre-push: scripts/check.sh fast failed (exit <status>). Fix it, or bypass once with: git push --no-verify` and exit 1.
- Exit 0.

The file header says what the hook does, that the harness setup scripts install it, and how to enable it on a fresh clone (`git config core.hooksPath .githooks`).

- [ ] **Step 4: Run the tests**

Run: `tests/pre-push.test.sh`
Expected: every case `ok`.

- [ ] **Step 5: Commit**

```bash
git add templates/githooks/pre-push tests/pre-push.test.sh
git commit -m "Add the pre-push hook that protects main and runs the fast check"
```

---

### Task 6: Install the pre-push hook from the setup scripts

Covers REQ-quality-hooks-4.5 to 4.8 and 4.10.

**Files:**
- Modify: `templates/lib.sh`, `templates/ios-setup.sh`, `templates/web-setup.sh`, `templates/android-setup.sh`
- Test: `tests/git-hooks-setup.test.sh`

**Interfaces:**
- Consumes: `backup_path`, `git_ignore` (`templates/lib.sh`); `templates/githooks/pre-push` (Task 5).
- Produces: `install_pre_push <project-dir>` in `templates/lib.sh`. It reads the source from the `githooks/` directory beside `lib.sh`, and returns 0 in every row of the table below.

- [ ] **Step 1: Write the failing tests in `tests/git-hooks-setup.test.sh`**

Every case loops over the three scripts. `STUB` is a directory under `$TMP_ROOT` that holds an `xcrun` exiting 1, so that `ios-setup.sh` skips the Xcode skills export, as in `tests/ios-setup.test.sh`.

```bash
SOURCE="$REPO/templates/githooks/pre-push"
setup() { # setup <script name> <project dir>: sets OUT and STATUS
  STATUS=0; OUT="$(PATH="$STUB:$PATH" "$REPO/templates/$1" "$2" </dev/null 2>&1)" || STATUS=$?
}
hooks_path() { git -C "$1" config --get core.hooksPath || true; }

REQ_quality_hooks_4_5_installs_the_hook_and_sets_the_hooks_path()
  # git_repo p; setup → cmp -s "$SOURCE" p/.githooks/pre-push, [ -x … ], hooks_path = ".githooks"
REQ_quality_hooks_4_5_second_run_changes_nothing()
  # setup twice → no .githooks/pre-push.bak-*, hooks_path still ".githooks"
REQ_quality_hooks_4_6_leaves_another_hooks_path_alone()
  # git config core.hooksPath .husky → STATUS 0, no p/.githooks, hooks_path = ".husky",
  # OUT contains "warning" and "templates/githooks/pre-push"
REQ_quality_hooks_4_7_backs_up_a_different_pre_push()
  # p/.githooks/pre-push contains "# mine" → grep -qx '# mine' p/.githooks/pre-push.bak-*,
  # cmp -s "$SOURCE" p/.githooks/pre-push, grep -qxF '.githooks/pre-push.bak-*' p/.gitignore
REQ_quality_hooks_4_8_installs_the_file_outside_git()
  # no git → cmp -s "$SOURCE" p/.githooks/pre-push; OUT contains "git config core.hooksPath .githooks"
REQ_quality_hooks_4_10_leaves_existing_git_hooks_alone()
  # git_repo p; printf '#!/bin/sh\n' > p/.git/hooks/pre-push; chmod +x → STATUS 0, no p/.githooks,
  # hooks_path empty, p/.git/hooks/pre-push unchanged, OUT contains "warning" and "templates/githooks/pre-push"
REQ_quality_hooks_4_5_ignores_the_sample_hooks()
  # a fresh git_repo holds only *.sample files in .git/hooks → the hook is installed (row 1)
REQ_quality_hooks_4_6_skips_a_subdirectory_of_a_repository()
  # git_repo r; mkdir r/app; setup on r/app → no r/app/.githooks, hooks_path empty, OUT contains "warning"
```

- [ ] **Step 2: Run the tests and check that they fail**

Run: `tests/git-hooks-setup.test.sh`
Expected: every case `FAIL`.

- [ ] **Step 3: Write `install_pre_push` in `templates/lib.sh`**

| Situation | Action |
|---|---|
| Not inside a git work tree | install the file; print `next: git init, then git config core.hooksPath .githooks` |
| Inside a repository whose top level is not the project (physical paths) | install nothing; warn |
| `core.hooksPath` set and different from `.githooks` | install nothing; warn |
| `core.hooksPath` unset and the directory `git rev-parse --git-path hooks` holds a file whose name does not end in `.sample` | install nothing; warn |
| Otherwise | install the file; `git config core.hooksPath .githooks` |

"Install the file" means: identical file already there, print `up to date: .githooks/pre-push`; a different one, copy it to `backup_path` first and call `git_ignore <project> '.githooks/pre-push.bak-*'`; then copy the source and make it executable. Each warning goes to standard error, starts with `warning:`, says why nothing was installed and ends with `Copy <absolute path of templates/githooks/pre-push> next to your hooks and call it from your pre-push hook.`

- [ ] **Step 4: Call it from the three setup scripts**

After `create_marker_and_docs`. Add the hook to each header comment (keep each `--help` `sed -n` range on the last header line) and `.githooks/` to each closing "Commit …" message.

- [ ] **Step 5: Run the tests**

Run: `tests/git-hooks-setup.test.sh && tests/ios-setup.test.sh && tests/web-setup.test.sh && tests/android-setup.test.sh`
Expected: every case `ok`.

- [ ] **Step 6: Commit**

```bash
git add templates tests/git-hooks-setup.test.sh
git commit -m "Install the pre-push hook from the setup scripts"
```

---

### Task 7: Session-start warning and check script line

Covers REQ-quality-hooks-4.9.

**Files:**
- Modify: `plugins/harness-sdlc/hooks/scripts/session-start.sh`
- Test: `tests/session-start.test.sh`

**Interfaces:**
- Consumes: `check_script` (`hooks/scripts/lib.sh`); the `context` helper of the test file; `git_repo`, `fake_check`.

- [ ] **Step 1: Add the failing tests to `tests/session-start.test.sh`**

```bash
REQ_quality_hooks_4_9_warns_when_the_hooks_path_is_not_set() {
  local p; p="$(new_harness_project)"; git_repo "$p"; mkdir "$p/.githooks"; touch "$p/.githooks/pre-push"
  context "$p" | grep -qF 'git config core.hooksPath .githooks' || fail "no warning"
}
REQ_quality_hooks_4_9_is_silent_when_the_hooks_path_is_set()      # same, after git config core.hooksPath .githooks
REQ_quality_hooks_4_9_is_silent_without_a_pre_push_file()          # git_repo only
REQ_quality_hooks_4_9_names_the_check_script_when_it_exists() {
  # with fake_check: context contains 'scripts/check.sh fast'; without: it does not
}
```

The two "silent" cases assert that the context does not contain `core.hooksPath`.

- [ ] **Step 2: Run the tests and check that they fail**

Run: `tests/session-start.test.sh`
Expected: the four new cases `FAIL`, the others `ok`.

- [ ] **Step 3: Change `session-start.sh`**

- When `$ROOT/.githooks/pre-push` exists and `git -C "$ROOT" config --get core.hooksPath` is not `.githooks`, append to the warnings: `- .githooks/pre-push is not active in this clone: tell the user to run \`git config core.hooksPath .githooks\`.`
- When `check_script "$ROOT"` succeeds, append to the context, after the "Blocking rules" line: `Quality: this project has scripts/check.sh. Edited files are formatted automatically, and \`scripts/check.sh fast\` (lint and unit tests) runs at the end of each turn and blocks it when it fails. Run \`scripts/check.sh fast\` yourself instead of calling the tools one by one.`

- [ ] **Step 4: Run the tests**

Run: `tests/session-start.test.sh`
Expected: every case `ok`.

- [ ] **Step 5: Commit**

```bash
git add plugins/harness-sdlc/hooks/scripts/session-start.sh tests/session-start.test.sh
git commit -m "Report an inactive pre-push hook and the check script at session start"
```

---

### Task 8: GitHub marketplace source

Covers REQ-quality-hooks-5.1 to 5.4.

**Files:**
- Modify: `dotfiles/settings.json`, `dotfiles/install.sh`, `.gitignore`, `templates/lib.sh`, `templates/ios.settings.json`, `templates/android.settings.json`, `templates/web.settings.json`
- Test: `tests/marketplace.test.sh`

**Interfaces:**
- Consumes: `merge_settings` (`templates/lib.sh`).
- Produces: the marketplace entry `"harness": {"source": {"source": "github", "repo": "OlivierGuillet/sdlc-harness"}}` in four settings files.

- [ ] **Step 1: Write the failing tests in `tests/marketplace.test.sh`**

```bash
GITHUB='{"source":"github","repo":"OlivierGuillet/sdlc-harness"}'
is_github() { jq -e --argjson g "$GITHUB" '.extraKnownMarketplaces.harness.source == $g' "$1" >/dev/null; }

sandbox() { # sets H (copy of the harness with only dotfiles/) and C (a Claude config directory)
  H="$(mktemp -d "$TMP_ROOT/harness.XXXXXX")"; cp -R "$REPO/dotfiles" "$H/dotfiles"; rm -f "$H/dotfiles/settings.generated.json"
  C="$(mktemp -d "$TMP_ROOT/claude.XXXXXX")"; mkdir -p "$TMP_ROOT/home"
}
install() { STATUS=0; OUT="$(HOME="$TMP_ROOT/home" CLAUDE_CONFIG_DIR="$C" "$H/dotfiles/install.sh" 2>&1)" || STATUS=$?; }

REQ_quality_hooks_5_1_global_template_uses_the_github_source() {
  is_github "$REPO/dotfiles/settings.json" || fail "not the github source"
  ! grep -qE 'HARNESS_ROOT|/Users/|/home/' "$REPO/dotfiles/settings.json" || fail "holds a path"
}
REQ_quality_hooks_5_2_replaces_a_directory_source() {
  sandbox
  echo '{"model":"x","extraKnownMarketplaces":{"harness":{"source":{"source":"directory","path":"/old/clone"}},"other":{"source":{"source":"github","repo":"a/b"}}},"enabledPlugins":{"mine@other":true}}' > "$C/settings.json"
  install; [ "$STATUS" = 0 ] || fail "install exited $STATUS: $OUT"
  is_github "$C/settings.json" || fail "source: $(jq -c .extraKnownMarketplaces.harness "$C/settings.json")"
  jq -e '.model == "x" and .extraKnownMarketplaces.other.source.repo == "a/b"
    and .enabledPlugins["mine@other"] and .enabledPlugins["harness-sdlc@harness"]' "$C/settings.json" >/dev/null \
    || fail "personal keys were lost"
}
REQ_quality_hooks_5_2_keeps_the_other_keys_of_the_entry()  # "autoUpdate": true beside the directory source → still true
REQ_quality_hooks_5_2_second_run_changes_nothing()        # install twice → generated settings identical
REQ_quality_hooks_5_3_project_templates_use_the_github_source() {
  local t; for t in ios android web; do is_github "$REPO/templates/$t.settings.json" || fail "$t"; done
}
REQ_quality_hooks_5_3_setup_replaces_a_directory_source_in_a_project() {
  # project settings {"extraKnownMarketplaces":{"harness":{"source":{"source":"directory","path":"/old"}}}}
  # web-setup.sh → is_github p/.claude/settings.json
}
REQ_quality_hooks_5_3_project_templates_allow_the_check_script() {
  # each template: .permissions.allow holds "Bash(scripts/check.sh:*)" and "Bash(./scripts/check.sh:*)"
}
REQ_quality_hooks_5_4_prints_the_migration_commands() {
  sandbox; install
  local c; for c in 'claude plugin marketplace update harness' 'claude plugin update harness-sdlc@harness' \
    'claude plugin marketplace remove harness' 'claude plugin marketplace add OlivierGuillet/sdlc-harness' \
    'claude plugin install harness-sdlc@harness'; do
    printf '%s' "$OUT" | grep -qF "$c" || fail "missing: $c"
  done
}
```

`rm -f` and `cp -R` here act only on the temporary copy. Never run `dotfiles/install.sh` itself outside this sandbox: it would relink the real `~/.claude`.

- [ ] **Step 2: Run the tests and check that they fail**

Run: `tests/marketplace.test.sh`
Expected: every case `FAIL` except `5_2_second_run_changes_nothing`.

- [ ] **Step 3: Change the dotfiles**

- `dotfiles/settings.json`: the `harness` entry becomes the `github` source.
- `dotfiles/install.sh`: remove the `${HARNESS_ROOT}` substitution; after the deep merge set `.extraKnownMarketplaces.harness.source` to the template's as a whole (the other keys of the entry stay); replace the closing "Next:" lines with two blocks, "Restart Claude Code, then:" (`claude plugin marketplace update harness`, `claude plugin update harness-sdlc@harness`) and "If `claude plugin marketplace list` still shows a folder for harness:" (`claude plugin marketplace remove harness`, `claude plugin marketplace add OlivierGuillet/sdlc-harness`, `claude plugin install harness-sdlc@harness`, `claude plugin install superpowers@claude-plugins-official`). Update the header comment.
- `.gitignore`: the comment above `dotfiles/settings.generated.json` says it is generated and holds the user's personal settings.

- [ ] **Step 4: Change the project templates and `merge_settings`**

- The three `templates/*.settings.json` gain the same `extraKnownMarketplaces.harness` entry (beside the Android marketplaces in the Android file) and the two `scripts/check.sh` permissions.
- `merge_settings`: after the deep merge, when the template has `extraKnownMarketplaces.harness.source`, the merged `source` is replaced by it as a whole.

- [ ] **Step 5: Run the tests**

Run: `for t in tests/*.test.sh; do "$t" || echo "FAILED: $t"; done`
Expected: no `FAIL`, no `FAILED:` line.

- [ ] **Step 6: Commit**

```bash
git add dotfiles .gitignore templates tests/marketplace.test.sh
git commit -m "Read the harness marketplace from GitHub"
```

---

### Task 9: Documents, independence test and version 0.6.0

Covers REQ-quality-hooks-6.1 and the "Documents" part of the spec.

**Files:**
- Modify: `README.md`, `dotfiles/CLAUDE.md`, `templates/project.CLAUDE.md`, `plugins/harness-sdlc/.claude-plugin/plugin.json`, `plugins/harness-sdlc/hooks/hooks.json` (its `description`), `tests/workflow-docs.test.sh`
- Test: `tests/layering.test.sh`, `tests/workflow-docs.test.sh`

- [ ] **Step 1: Write `tests/layering.test.sh`**

```bash
references() { # references <dir>: lines that name the template tooling
  grep -rniE 'copier|project/(ios|android)' "$1" 2>/dev/null || true
}
REQ_quality_hooks_6_1_detector_finds_a_planted_reference() {
  local d; d="$(new_project)"; echo 'run copier update' > "$d/x.md"; echo 'see project/ios/' > "$d/y.sh"
  [ "$(references "$d" | wc -l | tr -d ' ')" = 2 ] || fail "the detector missed a reference"
}
REQ_quality_hooks_6_1_plugin_and_dotfiles_do_not_name_the_template() {
  local out; out="$(references "$REPO/plugins"; references "$REPO/dotfiles")"
  [ -z "$out" ] || fail "$out"
}
```

Run: `tests/layering.test.sh`. Expected: both `ok` (this is a guard; the first case proves that it can fail).

- [ ] **Step 2: Add the failing document tests to `tests/workflow-docs.test.sh`**

```bash
plugin_version_is_0_6_0()        # replaces the 0.5.0 assertion inside plugin_json_has_no_cc_sdd
readme_documents_the_check_script() {
  local s; for s in 'scripts/check.sh format' 'scripts/check.sh fast' 'scripts/check.sh full' \
    'format-file.sh' 'check-fast.sh' 'templates/android-setup.sh' '.githooks/pre-push' \
    'claude plugin marketplace add OlivierGuillet/sdlc-harness' 'claude --plugin-dir plugins/harness-sdlc'; do
    grep -qF "$s" "$REPO/README.md" || fail "README does not name: $s"
  done
  ! grep -qF 'HARNESS_ROOT' "$REPO/README.md" || fail "README still names HARNESS_ROOT"
}
rules_name_the_check_script_and_the_push_rule() { # for dotfiles/CLAUDE.md and templates/project.CLAUDE.md
  grep -qF 'scripts/check.sh' "$REPO/$1" || fail "$1: no check script rule"
  grep -F -- '--no-verify' "$REPO/$1" | grep -qi 'never' || fail "$1: no rule against --no-verify"
  grep -qi 'pull request' "$REPO/$1" || fail "$1: does not send main through pull requests"
}
```

Run: `tests/workflow-docs.test.sh`. Expected: the new cases `FAIL`.

- [ ] **Step 3: Write the documents**

`README.md`:
- Layout block: add `templates/githooks/pre-push`, `templates/android-setup.sh`.
- "Install on a fresh machine": `claude plugin marketplace add OlivierGuillet/sdlc-harness`; the `install.sh` description loses the `${HARNESS_ROOT}` sentences and the paragraph about the `directory` source.
- Hook table: `format-file.sh` (PostToolUse, formats the edited file, reports a formatter error) and `check-fast.sh` (Stop and SubagentStop, **blocks** when `scripts/check.sh fast` fails), both "only in a project that has `scripts/check.sh`".
- New section "The check script": the contract table of the spec, the three additions (no file modified by `fast` and `full`, relative paths for `format`, five minutes and the 540-second limit), when each hook calls it, that a failing content is reported once, and that any project can write its own.
- New section "The pre-push hook": what it refuses, the first push of `main`, `--no-verify`, the table of situations of Task 6, and `git config core.hooksPath .githooks` on a fresh clone.
- "Android": `~/sdlc-harness/templates/android-setup.sh /path/to/project`, and the table row "does everything".
- "Shipping a change": bump `version`, push, `claude plugin marketplace update harness`, `claude plugin update harness-sdlc@harness` (once per project where the plugin is installed at project scope); try work in progress with `claude --plugin-dir plugins/harness-sdlc`. Remove the "Now (local `directory` marketplace)" bullet.
- "Moving to a claude.ai marketplace later": keep only the claude.ai step.

`dotfiles/CLAUDE.md` (under "Harness guardrails") and `templates/project.CLAUDE.md` (under "Rules"), same three rules in both:
- When the project has `scripts/check.sh`, it is the entry point for formatting, lint and tests: edited files are formatted by a hook, and `scripts/check.sh fast` runs at the end of each turn and blocks it when it fails. Run it instead of calling the tools one by one.
- `main` moves on the remote through pull requests: the pre-push hook refuses direct pushes to `main` and `master`.
- Never pass `--no-verify` to `git push` unless the user asks for that bypass explicitly; asked to push `main`, report the refusal and propose a pull request.

Neither file may name the template tooling (Step 1 checks it).

`plugin.json`: `"version": "0.6.0"`. `hooks.json`: the `description` mentions the check script hooks.

- [ ] **Step 4: Run everything**

Run: `for t in tests/*.test.sh; do "$t" || echo "FAILED: $t"; done; claude plugin validate . --strict && claude plugin validate plugins/harness-sdlc --strict`
Expected: no `FAIL`, no `FAILED:` line, both validations pass.

- [ ] **Step 5: Commit**

```bash
git add README.md dotfiles/CLAUDE.md templates/project.CLAUDE.md plugins tests
git commit -m "Document the check script and release 0.6.0"
```

---

## Completion

1. Every test file passes and both `claude plugin validate … --strict` commands pass, run fresh (superpowers:verification-before-completion).
2. Coverage: each of the 34 IDs appears in a test name. Check with the script of the `ears-spec` skill, `f=quality-hooks`, searching `tests/`.
3. A fresh subagent reviews the whole branch against the spec (rule of this repository for installer and hook changes).
4. superpowers:finishing-a-development-branch. The rollout of the spec (merge, push, `install.sh`, plugin update) is run by the owner, or when the owner asks: no agent pushes or merges on its own.
