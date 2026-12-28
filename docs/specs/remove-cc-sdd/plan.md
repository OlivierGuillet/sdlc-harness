# Remove cc-sdd Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Take cc-sdd out of the harness. Specs and plans are written by superpowers into `docs/specs/<feature>/`. EARS criteria and their IDs stay, and ADRs are written at the end of brainstorming.

**Architecture:** Bash hooks in `plugins/harness-sdlc/hooks/scripts/` read spec files through `lib.sh`. The installers in `templates/` share `templates/lib.sh`. Docs tests grep the rule files. Each task changes one layer together with its tests.

**Tech Stack:** bash, jq, awk. Plain bash tests in `tests/*.test.sh` using `tests/lib.sh` (`run_case`, `fail`, `finish`, `new_project`, `new_harness_project`, `MARKER`).

**Spec:** `docs/specs/remove-cc-sdd/design.md`

## Global Constraints

- All text (code, comments, docs, messages, commit messages) is in English.
- Spec files are exactly `docs/specs/<feature>/design.md` and `docs/specs/<feature>/requirements.md`, where `<feature>` is one directory level. Nothing else under `docs/specs/` is linted or counted.
- A feature folder that has a `requirements.md` is legacy: its criteria come from `requirements.md` only. Otherwise they come from `design.md`.
- New-workflow text never names a cc-sdd command, never says `npx cc-sdd`, and never sends a document to `docs/superpowers/`. cc-sdd may be named only in notes about projects set up with it earlier.
- Shared doc phrases. Tests grep these literally, so every rule file must contain them:
  - `docs/specs/<feature>/design.md`
  - `docs/specs/<feature>/plan.md`
  - `docs/specs/<feature>/ui/`
  - a line containing `end of brainstorming` and `ADR`
  - a line containing `docs/superpowers/` and `never` (case-insensitive)
  - a line containing `tasks.md` and `writing-plans` (the legacy route)
  - the rule files are `README.md`, `dotfiles/CLAUDE.md`, `templates/project.CLAUDE.md`, and the session-start context for the first three phrases and the ADR line.
- Installers stay idempotent and non-destructive. `--no-cc-sdd` is still accepted, does nothing, and prints `note: --no-cc-sdd is no longer needed (cc-sdd is not installed by the harness)`.
- `require-spec` decision logic is unchanged. Only its file list and message change.
- The ADR alert condition is unchanged: decision documents exist and `docs/adr/` holds no `NNNN-*.md`.
- Plugin version `0.4.0`.
- Full suite: `for t in tests/*.test.sh; do "$t" || echo "FAILED: $t"; done`, which must print no `FAILED`. Also run `claude plugin validate . --strict && claude plugin validate plugins/harness-sdlc --strict`.

## Review Focus

- A `plan.md` or `ui/notes.md` with `[REQ-x-1.1] add the test` lines is written. Expected: lint-ears stays silent.
- A legacy folder has `requirements.md` and a `design.md` with an `#### Acceptance Criteria` block. Expected: counted once, from `requirements.md`.
- `docs/specs/<f>/ui/design.md` (nested) exists. Expected: it is not a spec file.
- An old command line `web-setup.sh . --no-cc-sdd` is run. Expected: exit 0 with the note, and no npx is ever invoked.
- A project's only design doc is under `docs/superpowers/specs/`. Expected: no ADR alert, and no criteria counted.

---

### Task 1: Spec file scope (lib.sh, lint-ears, require-spec)

**Files:**
- Modify: `plugins/harness-sdlc/hooks/scripts/lib.sh` (`spec_files`)
- Modify: `plugins/harness-sdlc/hooks/scripts/lint-ears.sh` (path filter)
- Modify: `plugins/harness-sdlc/hooks/scripts/require-spec.sh` (header comment, deny message)
- Create: `tests/require-spec.test.sh`
- Modify: `tests/lint-ears.test.sh`

**Interfaces:**
- Produces:
  - `spec_files` prints the absolute paths of `$ROOT/docs/specs/*/design.md` and `$ROOT/docs/specs/*/requirements.md` that exist (one level only).
  - `is_spec_file <rel-path>` returns 0 when the path matches `docs/specs/<one segment>/design.md` or `.../requirements.md`. It is used by lint-ears and later tasks.

- [ ] **Step 1: Write failing tests.** In `tests/require-spec.test.sh`, the hook is fed a PreToolUse JSON for `Write` on `src/app.ts`, with `CLAUDE_PROJECT_DIR` set. Copy the input shape from `tests/require-subagent.test.sh`. The cases:
  - `allows_code_with_ears_criterion_in_design_md`: `docs/specs/login/design.md` contains `#### Acceptance Criteria` and `1. When the user taps Save, the app shall store the scan.`. Expect no `deny` in the output.
  - `allows_code_with_legacy_requirements_md`: the same criterion is in `requirements.md`. Expect no deny.
  - `denies_code_when_criteria_only_in_plan_md`: `plan.md` holds `- [REQ-login-1.1] When the user taps Save, the app shall store the scan.`. Expect a deny.
  - `deny_message_points_to_design_md`: there is no spec. The deny reason contains `docs/specs/<feature>/design.md` and does not contain `cc-sdd` or `kiro`.

  Add to `tests/lint-ears.test.sh`:
  - `checks_criteria_in_design_md`: a non-EARS criterion in `docs/specs/x/design.md` gives exit 2.
  - `ignores_req_lines_in_plan_md`: `docs/specs/x/plan.md` with `- [REQ-x-1.1] add the test` gives exit 0 and no output.
  - `ignores_nested_ui_design_md`: `docs/specs/x/ui/design.md` with a non-EARS criterion gives exit 0.
- [ ] **Step 2: Run the tests.** `tests/require-spec.test.sh; tests/lint-ears.test.sh`. Expected: the new cases FAIL. The `deny_message` case fails on the wording, and the plan.md and nested cases fail because all `*.md` files are scanned today.
- [ ] **Step 3: Implement** `is_spec_file` and the new `spec_files` in `lib.sh`. lint-ears uses `is_spec_file "$rel" || exit 0`. The require-spec deny message becomes: `harness: no EARS requirement found in docs/specs/. Write the feature's requirements first, during brainstorming, in docs/specs/<feature>/design.md (## Requirements, following the ears-spec skill), before editing ${rel}. Tests count as code: TDD starts from the requirement IDs.` Update the header comments to match.
- [ ] **Step 4: Run the full suite.** Expected: no `FAILED`.
- [ ] **Step 5: Commit** with the message `Limit spec files to design.md and requirements.md`.

### Task 2: session-start

**Files:**
- Modify: `plugins/harness-sdlc/hooks/scripts/session-start.sh`
- Modify: `tests/session-start.test.sh`

**Interfaces:**
- Consumes: `spec_criteria <file>` (unchanged).

- [ ] **Step 1: Rewrite the tests.**
  - Replace `workflow_names_discovery`, `workflow_requires_adr_after_discovery_and_design`, `workflow_places_ui_design_before_technical_design` and `workflow_limits_brainstorming_to_work_without_a_spec` with:
    - `workflow_names_spec_paths`: the context contains `docs/specs/<feature>/design.md`, `docs/specs/<feature>/plan.md` and `docs/specs/<feature>/ui/`.
    - `workflow_has_no_cc_sdd_commands`: the context matches neither `/kiro-` nor `npx cc-sdd`.
    - `workflow_requires_adr_at_end_of_brainstorming`: one line matches `end of brainstorming.*ADR`.
    - `workflow_routes_legacy_tasks_to_writing_plans`: one line contains both `tasks.md` and `writing-plans`.
    - `no_warning_about_missing_cc_sdd`: a harness project without `.claude/skills/kiro-spec-init` gets a context that does not contain `cc-sdd skills are not installed`.
  - Add:
    - `counts_criteria_from_design_md`: a feature `login` whose `design.md` has 2 criteria. The context contains `login (2 criteria)`.
    - `counts_legacy_from_requirements_md_only`: `requirements.md` has 3 criteria and `design.md` has an `#### Acceptance Criteria` block with 1 item. The context shows `(3 criteria)`.
    - `warns_when_new_design_exists_without_adr`: `docs/specs/login/design.md` exists and there is no ADR. The warning names `design.md`.
    - `silent_about_superpowers_dir`: only `docs/superpowers/specs/2026-01-01-x-design.md` exists. There is no ADR warning, and `Current specs: none yet`.
  - Keep the existing roadmap, design, ADR-silence and CLAUDE.md cases. Make the CLAUDE.md warning case also assert that the warning does not contain `kiro`.
- [ ] **Step 2: Run** `tests/session-start.test.sh`. Expected: the new cases FAIL.
- [ ] **Step 3: Implement.**
  - Per feature folder, the count comes from `requirements.md` if it exists, else from `design.md`.
  - Drop the cc-sdd warning.
  - The ADR alert text becomes: `Design documents exist but docs/adr/ has no ADR records: read the design.md files under docs/specs/ (and docs/steering/roadmap.md or brief.md files when present), then propose one ADR per choice made between real alternatives (adr skill).`
  - The CLAUDE.md warning drops `(cc-sdd may have rewritten it)` and the `/kiro-impl` sentence. It keeps `templates/install-claude-md.sh`.
  - The workflow text is rewritten to cover:
    - brainstorming writes `docs/specs/<feature>/design.md` (`## Requirements` in EARS, approved before the rest of the design; IDs `REQ-<feature>-<N>.<M>`);
    - UI screens are designed after the requirements section is approved, kept in `docs/specs/<feature>/ui/`;
    - at the end of brainstorming, one ADR per choice between real alternatives, before writing-plans;
    - writing-plans writes `docs/specs/<feature>/plan.md`;
    - never write documents under `docs/superpowers/`;
    - the legacy route: a feature with `requirements.md` and an approved `tasks.md` goes from `tasks.md` to writing-plans;
    - execution and blocking rules as before. The blocking line says "an EARS spec in docs/specs".
- [ ] **Step 4: Run the full suite.** Expected: no `FAILED`.
- [ ] **Step 5: Commit** with the message `Describe the cc-sdd-free workflow at session start`.

### Task 3: Skills and plugin metadata

**Files:**
- Modify: `plugins/harness-sdlc/skills/ears-spec/SKILL.md`
- Modify: `plugins/harness-sdlc/skills/adr/SKILL.md`
- Modify: `plugins/harness-sdlc/.claude-plugin/plugin.json`
- Modify: `tests/workflow-docs.test.sh`

- [ ] **Step 1: Add failing cases** to `tests/workflow-docs.test.sh`:
  - `ears_skill_has_no_cc_sdd`: `ears-spec/SKILL.md` matches neither `cc-sdd` nor `kiro`.
  - `ears_skill_names_design_md`: it contains `docs/specs/<feature>/design.md`.
  - `adr_skill_triggers_at_end_of_brainstorming`: `adr/SKILL.md` contains `end of brainstorming`.
  - `plugin_json_has_no_cc_sdd`: `plugin.json` does not contain `cc-sdd`, and `jq -r .version` gives `0.4.0`.
- [ ] **Step 2: Run** `tests/workflow-docs.test.sh`. Expected: these FAIL.
- [ ] **Step 3: Edit.**
  - ears-spec:
    - the description says it covers EARS requirements in `docs/specs/<feature>/design.md` (or a legacy `requirements.md`);
    - remove the "companion" framing;
    - show the `## Requirements` / `### Requirement N` / `#### Acceptance Criteria` structure;
    - ID example `docs/specs/login/design.md` gives `REQ-login-2.3`;
    - the coverage script takes `requirements.md` if present, else `design.md`;
    - the explicit-ID sentence says "spec written without numbered requirements".
  - adr: add the trigger "at the end of brainstorming, once `design.md` is approved and before `writing-plans`, for each choice made between real alternatives".
  - plugin.json:
    - description: `SDLC guardrails: EARS requirements, Architecture Decision Records, and hooks that enforce them in projects containing a .harness marker file.`;
    - drop the `cc-sdd` keyword;
    - version `0.4.0`.
- [ ] **Step 4: Run the full suite and plugin validation.** Expected: no `FAILED`, and validation passes.
- [ ] **Step 5: Commit** with the message `Drop cc-sdd from the skills and plugin metadata`.

### Task 4: Installers

**Files:**
- Modify: `templates/lib.sh` (delete `offer_cc_sdd`, `explain_cc_sdd_failure`)
- Modify: `templates/ios-setup.sh`, `templates/web-setup.sh`, `templates/install-claude-md.sh` (comments only)
- Modify: `tests/ios-setup.test.sh`, `tests/web-setup.test.sh`

**Interfaces:**
- Consumes: `merge_settings`, `create_marker_and_docs` (unchanged).

- [ ] **Step 1: Rewrite the tests.**
  - Delete the cc-sdd cases:
    - in ios-setup: `installs_claude_md_even_when_cc_sdd_fails` and `replaces_claude_md_written_by_cc_sdd`;
    - in web-setup: `keeps_a_hand_written_claude_md_when_cc_sdd_overwrites_it`, `installs_cc_sdd_then_the_harness_claude_md`, `reports_a_cc_sdd_failure` and `does_not_run_npx_unless_asked`.
  - Add to each file:
    - `never_runs_npx`: a stub `npx` writes `npx-args`. Run the setup with `echo y |` on stdin and without `--no-cc-sdd`. Expect exit 0 and no `npx-args`.
    - `accepts_legacy_no_cc_sdd_flag`: `--no-cc-sdd` exits 0 and the output contains `--no-cc-sdd is no longer needed`.
    - `backs_up_a_foreign_claude_md`: `CLAUDE.md` contains `# mine`. After setup, the first line is `$MARKER` and a `CLAUDE.md.bak-*` contains `# mine`.
  - Drop `--no-cc-sdd` from the other cases' invocations.
- [ ] **Step 2: Run** `tests/ios-setup.test.sh; tests/web-setup.test.sh`. Expected: `never_runs_npx` and `accepts_legacy_no_cc_sdd_flag` FAIL.
- [ ] **Step 3: Implement.**
  - Remove the cc-sdd step and its exit-1 path from both setups.
  - `--no-cc-sdd` prints the note from the Global Constraints.
  - Update the usage lines and header comments.
  - Delete the two functions from `templates/lib.sh`.
  - In `install-claude-md.sh`, remove the cc-sdd comment lines. Its behaviour is unchanged.
  - `grep -rn 'cc-sdd\|kiro' templates/*.sh` returns only the `--no-cc-sdd` handling.
- [ ] **Step 4: Run the full suite.** Expected: no `FAILED`.
- [ ] **Step 5: Commit** with the message `Stop installing cc-sdd from the setup scripts`.

### Task 5: Project CLAUDE.md template

**Files:**
- Modify: `templates/project.CLAUDE.md`
- Modify: `tests/install-claude-md.test.sh`, `tests/workflow-docs.test.sh` (project-template cases)

- [ ] **Step 1: Rewrite the tests.**
  - In install-claude-md:
    - `content_names_superpowers_and_forbids_kiro_impl` becomes `content_names_superpowers_workflow`: it greps `superpowers`, `brainstorming`, `test-driven-development`, `writing-plans`, `docs/specs/<feature>/design.md` and `docs/specs/<feature>/plan.md`. The legacy line still says the installed cc-sdd skills are not used: grep `kiro-` only on a line containing `not used`.
    - Delete `does_not_forbid_kiro_validate`.
    - `requires_an_adr_after_discovery_and_design` becomes `requires_an_adr_at_end_of_brainstorming`: a non-table line matches `end of brainstorming.*ADR`.
    - `places_ui_design_between_requirements_and_design` asserts that one line contains `docs/specs/<feature>/ui/` and `requirements`.
  - In workflow-docs:
    - the project-template brainstorming case asserts the legacy line (`tasks.md` with `writing-plans`) instead of `not covered by a cc-sdd spec`;
    - add `project_template_forbids_superpowers_dir`: a line contains `docs/superpowers/` and `never`.
- [ ] **Step 2: Run** both test files. Expected: the changed cases FAIL.
- [ ] **Step 3: Rewrite `templates/project.CLAUDE.md`** to match `design.md` § "The new workflow", "Spec format", "ADRs" and "Legacy cc-sdd projects":
  - keep the first-line marker and the Language, main-session, branch and merge rules;
  - Paths: specs and plans in `docs/specs/<feature>/`, ADRs in `docs/adr/`, never `docs/superpowers/`;
  - steering is optional reading when `docs/steering/` exists;
  - Maintenance: remove the `npx cc-sdd` note.
- [ ] **Step 4: Run the full suite.** Expected: no `FAILED`.
- [ ] **Step 5: Commit** with the message `Rewrite the project CLAUDE.md for the cc-sdd-free workflow`.

### Task 6: Global rules, README, repo CLAUDE.md

**Files:**
- Modify: `dotfiles/CLAUDE.md`, `README.md`, `CLAUDE.md`
- Modify: `tests/workflow-docs.test.sh` (README and global-rules cases)

- [ ] **Step 1: Rewrite the tests.**
  - The README and global-rules brainstorming cases assert the legacy line instead of `not covered by a cc-sdd spec`.
  - Add, for both files:
    - `*_names_spec_paths`: the three paths;
    - `*_requires_adr_at_end_of_brainstorming`;
    - `*_forbids_superpowers_dir`;
    - `*_has_no_cc_sdd_install`: no `npx cc-sdd` and no `/kiro-spec-init`.
  - Add `repo_claude_md_has_no_cc_sdd`: the repo `CLAUDE.md` does not contain `cc-sdd`.
- [ ] **Step 2: Run** `tests/workflow-docs.test.sh`. Expected: the new cases FAIL.
- [ ] **Step 3: Edit.**
  - `dotfiles/CLAUDE.md`:
    - replace "Specs: cc-sdd, execution: superpowers" with the new phase table and the paths rule;
    - the brainstorming bullet becomes: `brainstorming` for every new piece of work, writing `docs/specs/<feature>/design.md`; a legacy feature with `requirements.md` and an approved `tasks.md` goes straight from `tasks.md` to `writing-plans`;
    - add the ADR rule at the end of brainstorming;
    - remove the cc-sdd install, `/kiro-impl` and "cc-sdd never writes ADRs" lines;
    - in "Harness guardrails", remove "(cc-sdd)" wording if any.
  - `README.md`:
    - remove the cc-sdd install and usage text, and any setup-script mention of the cc-sdd prompt;
    - describe the workflow, the paths and the ADR timing;
    - add a short "Projects set up with cc-sdd" note: existing specs keep working, rerun `install-claude-md.sh`, the `kiro-*` skills can be deleted.
  - Repo `CLAUDE.md`: the non-interactive example becomes `e.g. \`npm create vite@latest my-app -- --no-interactive\``.
- [ ] **Step 4: Run the full suite and plugin validation.** Expected: no `FAILED`, and validation passes. `grep -rn 'cc-sdd' --exclude-dir=.git --exclude-dir=docs .` shows only legacy notes and the `--no-cc-sdd` handling.
- [ ] **Step 5: Commit** with the message `Rewrite the global rules and README without cc-sdd`.
