# Drop cc-sdd Compatibility Implementation Plan: steps 1 to 4

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Accept a reason in a removed criterion (harness 0.4.1), then give every feature of Save My Ink a single spec file, `design.md`.

**Architecture:** Task 1 changes one regular expression in the hooks' `lib.sh`, on branch `feat/removal-reason` of this repository. Tasks 2 and 3 change only documents and skills in the Save My Ink repository, on its branch `docs/single-spec-file`. Tasks 4 and 5 do the same in RK Planner (step 3). Tasks 6 and 7 drop the compatibility from this repository (step 4, harness 0.5.0). Step 5 only reruns the installer on both projects.

**Tech Stack:** bash, jq, awk, git. Plain bash tests in `tests/*.test.sh`.

**Spec:** `docs/specs/drop-cc-sdd-compatibility/design.md`

## Global Constraints

- All text is in English. No absolute machine path in a versioned file.
- Never commit on `main`, never push, never merge.
- The hooks are read live from this working tree by every project: keep the harness suite green at each commit, and stay on `feat/removal-reason` during Tasks 2 and 3.
- No acceptance criterion changes: same text, same number, same order. Specs move verbatim.
- Only `requirements.md`, `spec.json` and `.claude/skills/kiro-*` are deleted. `research.md`, `brief.md`, `tasks.md`, `ui/`, device records, `docs/settings/`, `docs/steering/` and the other skills stay.
- `docs/superpowers/plans/` is not modified. In ADRs only the path changes, never the decision, date or status.
- `CLAUDE.md` in Save My Ink still names `requirements.md` in its legacy section. It is the installed template and stays as is until step 5.
- Commit messages end with the attribution lines given in the dispatch.

## Review Focus

- A line `~~…~~ (removed 2026-12-24: x) The app works (now)`. Expected: refused, the text after the closing parenthesis is not a reason.
- A reason containing parentheses, `(removed 2026-12-24: one cap (ADR 0015))`. Expected: accepted.
- `(removedx)` and `(removed` with no closing parenthesis. Expected: refused.
- A partly struck line with a reason, `~~The app~~ works (removed: x)`. Expected: refused.
- An ADR line that names both files. Expected: one `design.md` mention holding every section name and every REQ ID of the two old ones.

---

### Task 1: Accept a removal reason (harness 0.4.1)

**Files:**
- Modify: `plugins/harness-sdlc/hooks/scripts/lib.sh` (`is_ears` and its comment)
- Modify: `plugins/harness-sdlc/hooks/scripts/lint-ears.sh` (message)
- Modify: `plugins/harness-sdlc/skills/ears-spec/SKILL.md:64-66`
- Modify: `plugins/harness-sdlc/.claude-plugin/plugin.json` (version `0.4.1`)
- Test: `tests/lint-ears.test.sh`

**Interfaces:**
- Produces: `is_ears <text>` returns 0 for a sentence struck through as a whole and followed by `(removed)` or `(removed <reason>)`.

- [ ] **Step 1: Write the failing tests**, next to `accepts_a_removed_criterion`, each with its `run_case`

```bash
accepts_a_removed_criterion_with_a_reason() {
  local out
  out="$(lint "1. ~~The app shall remember the password.~~ (removed 2026-12-24: a skill has one cap, ADR 0015)" \
              "2. ~~The app shall log out.~~ (removed 2026-12-24: one cap (ADR 0015), not two)" \
              "3. ~~The app shall vibrate.~~ (removed: not needed)" \
              "4. **~~The app shall beep.~~** *(Removed 2026-12-24)*." \
              "- [REQ-login-1.5] ~~The app shall blink.~~ (removed 2026-12-24: x)")" \
    || fail "a removed criterion with a reason was rejected: $out"
}

rejects_a_malformed_removal() {
  local line
  for line in "1. ~~Login works.~~ (removed 2026-12-24: x) The app works (now)" \
              "1. ~~Login works.~~ (removed) The app works (now)" \
              "1. ~~Login works.~~ (removedx)" \
              "1. ~~Login works.~~ (removed 2026-12-24: x" \
              "1. ~~The app~~ works (removed: x)" \
              "1. Login works. (removed 2026-12-24: x)" \
              "1. ~~a~~ Login works ~~b~~ (removed: x)"; do
    if lint "$line" >/dev/null; then fail "accepted: $line"; fi
  done
}

shows_both_removal_forms_in_the_message() {
  local out
  out="$(lint "1. Login works.")" || true
  printf '%s' "$out" | grep -qF '~~<old sentence>~~ (removed)' || fail "bare form missing: $out"
  printf '%s' "$out" | grep -qF '~~<old sentence>~~ (removed <reason>)' || fail "reason form missing: $out"
}
```

- [ ] **Step 2: Run** `tests/lint-ears.test.sh`. Expected: the first and third fail; the second passes already and guards the change.
- [ ] **Step 3: Extend the regular expression in `is_ears`.** After `[Rr]emoved`, allow an optional reason: a space, or a colon, then text in which parentheses are balanced, one level deep: `([[:space:]:]([^()]|\([^()]*\))*)?`. Update the comment above it.
- [ ] **Step 4: Update the lint message** to show both forms on two lines, and the sentence in `SKILL.md` to say that `(removed)` may carry a reason, with the example `~~<old sentence>~~ (removed 2026-12-24: <reason>)`.
- [ ] **Step 5: Set the version to `0.4.1`** in `plugin.json`.
- [ ] **Step 6: Run** `for t in tests/*.test.sh; do "$t" || echo "FAILED: $t"; done` and `claude plugin validate . --strict && claude plugin validate plugins/harness-sdlc --strict`. Expected: no `FAILED`, both validations pass.
- [ ] **Step 7: Commit** `Accept a reason in a removed criterion`.

### Task 2: One spec file per feature in Save My Ink

**Repository:** Save My Ink (path in the dispatch), new branch `docs/single-spec-file` from `main`. The modified `CLAUDE.md` in the working tree belongs to Task 3: do not stage it.

**Files:**
- Modify: `docs/specs/{document-capture,ink-saver-printing,ink-saver-processing}/{design.md,tasks.md}`
- Delete: `requirements.md` and `spec.json` of the same three features
- Modify: the 15 ADRs, 3 `ui/README.md` and 1 `brief.md` listed by `git grep -n 'requirements\.md' -- docs ':!docs/superpowers' ':!docs/specs/*/tasks.md' ':!docs/settings'`

**Interfaces:**
- Produces: `docs/specs/<feature>/design.md` with the sections of both old files.

- [ ] **Step 1: Record the baseline.** For each feature, save the output of `ids` (below) on `requirements.md`; save the output of the harness `session-start.sh` run with `CLAUDE_PROJECT_DIR` set to the project. Expected: 226 criteria in 3 specs.

```bash
ids() { awk '/^#+ /{a=/^#### Acceptance Criteria/} /^### Requirement [0-9]+/{match($0,/[0-9]+/);r=substr($0,RSTART,RLENGTH)} a&&/^[0-9]+\. /{print r "." $0}' "$1"; }
```

- [ ] **Step 2: Merge each feature**, writing to a temporary file first, since `design.md` is also an input

```bash
body() { awk 'NR==1{next} !s&&/^[[:space:]]*$/{next} {s=1;print}' "$1"; }
{ printf '# %s\n\n' "$f"; body requirements.md; printf '\n'; body design.md; } > "$tmp"
```

- [ ] **Step 3: Check each merge before deleting anything.** `ids` of the new file equals the baseline; the new file without its first two lines equals `body` of the old requirements, one blank line, `body` of the old design (`cmp`); no `##` heading appears twice; `lint-ears.sh` on the new file exits 0.
- [ ] **Step 4: `git rm`** the three `requirements.md` and the three `spec.json`.
- [ ] **Step 5: Update the mentions**, by the section "Mentions of `requirements.md`" of the spec:
  - ADR line naming only `docs/specs/<f>/requirements.md`: change the path.
  - ADR line naming both files of the same feature: one mention, at the place of the first, with the contents of both parentheses, sections first, separated by `; `. Example: `docs/specs/document-capture/design.md (Testing Strategy, File Structure Plan; all REQ-document-capture IDs)`.
  - "Drawn on <date> from `requirements.md`" and "If a screen and `requirements.md` disagree": "the Requirements section of `design.md`".
  - "Boundary Context of `requirements.md`" and "The term … in `requirements.md`": `design.md`.
  - The brief: "The Requirements section of `design.md` holds …".
- [ ] **Step 6: Add the archive note** to the three `tasks.md`, after the title and a blank line, with the feature name filled in

```markdown
> Archive: this feature was planned with cc-sdd and its tasks are done. New
> work goes through `docs/specs/<feature>/plan.md` (created when needed).
```

- [ ] **Step 7: Verify.** `session-start.sh` reports the same criteria as the baseline and no warning. `git grep -l 'requirements\.md'` lists only `CLAUDE.md`, `docs/superpowers/plans/*`, `docs/specs/*/tasks.md`, `docs/settings/*` and `.claude/skills/kiro-*`. In ADRs, `git diff -U0 docs/adr` shows only `- Related:` lines, and every REQ ID and section name of a removed line is in its replacement.
- [ ] **Step 8: Commit** `docs: keep requirements and design in one spec file per feature`.

### Task 3: Remove the kiro skills and commit the harness rules in Save My Ink

**Files:**
- Delete: `.claude/skills/kiro-*` (17 directories, 33 tracked files)
- Modify: `CLAUDE.md` (already changed in the working tree by the harness installer)

- [ ] **Step 1: `git rm -r`** the 17 directories. Expected: `git ls-files '.claude/skills/kiro-*'` prints nothing, and the other 11 skill directories are still there.
- [ ] **Step 2: Commit** `chore: remove the unused kiro skills`.
- [ ] **Step 3: Check `CLAUDE.md`** against the harness `templates/project.CLAUDE.md`: every difference is project content that the installer keeps. Then commit it alone: `docs: install the harness rules without cc-sdd`.
- [ ] **Step 4: Verify.** `git status --short` is empty, `session-start.sh` still reports 226 criteria and no warning, and `git diff --stat main` shows no file outside `docs/`, `.claude/skills/kiro-*` and `CLAUDE.md`.

---

## Step 3: RK Planner

State on 2026-12-28 at the start of step 3: everything is on `main` (34c58cf), the tree is clean and no other branch exists. 304 criteria: character-core 76, equipment-planner 62, game-data-pipeline 71, implant-designer 54, perk-planner 41. 2912 tests in 172 files and the type check pass. Task 14.2 of `game-data-pipeline` is now done, so 3 manual checks remain open, not 4. The Global Constraints above apply, with "Save My Ink" read as "RK Planner". One exception: `docs/settings/` (cc-sdd templates, used by nothing) is removed, as the project owner chose for Save My Ink.

### Task 4: One spec file per feature in RK Planner

**Repository:** RK Planner (path in the dispatch), new branch `docs/single-spec-file` from `main`.

**Files:**
- Modify: `docs/specs/{character-core,equipment-planner,game-data-pipeline,implant-designer,perk-planner}/{design.md,tasks.md}`
- Delete: `requirements.md` and `spec.json` of the same five features
- Modify: `packages/app/test/coverage.test.ts:33`, `packages/engine/test/coverage.test.ts:8`, `packages/pipeline/test/coverage.test.ts:7`
- Modify: ADRs 0003, 0004, 0005, 0008, 0009, 0011, 0012, 0013, 0014 and 0015 (`- Related:` line)

- [ ] **Step 1: Record the baseline**, merge and check each feature exactly as in Steps 1 to 3 of Task 2 (functions `ids` and `body` below). Expected: 304 criteria in 5 specs.

```bash
ids() { awk '/^#+ /{a=/^#### Acceptance Criteria/} /^### Requirement [0-9]+/{match($0,/[0-9]+/);r=substr($0,RSTART,RLENGTH)} a&&/^[0-9]+\. /{print r "." $0}' "$1"; }
body() { awk 'NR==1{next} !s&&/^[[:space:]]*$/{next} {s=1;print}' "$1"; }
{ printf '# %s\n\n' "$f"; body requirements.md; printf '\n'; body design.md; } > "$tmp"
```

  Per feature: `ids` of the new file equals `ids` of the old `requirements.md`; the new file without its first two lines equals `body` of the old requirements, one blank line, `body` of the old design (`cmp`); no `##` heading appears twice; `lint-ears.sh` on the new file exits 0.
- [ ] **Step 2: Point the three coverage tests to `design.md`.** Only the file name in the path changes. In `engine` and `pipeline` the constant `REQUIREMENTS` keeps its name. The expected counts (41, 54, 62, 70) do not change.
- [ ] **Step 3: `git rm`** the five `requirements.md` and the five `spec.json`.
- [ ] **Step 4: Update the mentions.**
  - ADR line naming only `docs/specs/<f>/requirements.md`: change the path.
  - ADR line naming both files of the same feature: one mention, at the place of the first, holding the contents of both parentheses, sections first, separated by `; `. Example: `docs/specs/character-core/design.md (BuildStorage, PlannerStore; REQ-character-core-10.1, 10.2), ADR 0008`.
  - `docs/specs/character-core/design.md`, the bullet "`docs/specs/game-data-pipeline/requirements.md`, `design.md`, `tasks.md`:" becomes "`docs/specs/game-data-pipeline/design.md`, `tasks.md`:". This is the only reworded line inside a merged spec; make it after the `cmp` of Step 1.
- [ ] **Step 5: Add the archive note** to each `tasks.md`, after the title and a blank line, followed by a blank line. `character-core` and `game-data-pipeline`:

```markdown
> Archive: this feature was planned with cc-sdd and its tasks are done. New
> work goes through `docs/specs/<feature>/plan.md` (created when needed).
```

  `equipment-planner` (4.3), `implant-designer` (5.3) and `perk-planner` (6.3):

```markdown
> Archive: only task <N.M>, a manual check by the project owner, is still open.
> New work goes through `docs/specs/<feature>/plan.md`.
```

- [ ] **Step 6: Verify.** `npx --no-install vitest run` passes 2912 tests and `npm run typecheck` passes. `session-start.sh` reports the baseline counts (its warning about an older `CLAUDE.md` stays until Task 5). `git grep -l 'requirements\.md'` lists only `CLAUDE.md`, `docs/superpowers/plans/*`, `docs/specs/*/tasks.md`, `docs/settings/*` and `.claude/skills/kiro-*`.
- [ ] **Step 7: Commit** `docs: keep requirements and design in one spec file per feature`.

### Task 5: Remove the cc-sdd leftovers and install the harness rules in RK Planner

- [ ] **Step 1: `git rm -r`** the 17 `.claude/skills/kiro-*` directories (33 files) and `docs/settings` (16 files). Commit `chore: remove the unused kiro skills and cc-sdd templates`.
- [ ] **Step 2: Install `CLAUDE.md`** with the harness `templates/install-claude-md.sh`, run on the project. The current file is byte-identical to the harness template at commit `6399d17`, so it holds no project content. Expected: identical to `templates/project.CLAUDE.md`, and the old one saved as an ignored `CLAUDE.md.bak-*`. Commit it alone: `docs: install the harness rules without cc-sdd`.
- [ ] **Step 3: Verify.** `git status --short` is empty; `session-start.sh` reports 304 criteria and no warning; `git diff --stat main` shows nothing outside `docs/`, `.claude/skills/kiro-*`, `CLAUDE.md` and the three `coverage.test.ts`.

---

## Step 4: harness 0.5.0

Both migrations are on `main` of their projects. Branch `feat/drop-cc-sdd-compatibility` of this repository. Every edit is live in both projects at once: `lib.sh` and the hooks must be valid at each save.

**Constraints for both tasks**
- The only spec file is `docs/specs/<feature>/design.md`, one directory level.
- Decision logic other than the legacy cases does not change.
- No text says that something was dropped, used to exist or is no longer supported: the files describe the present.
- Full suite and both validations, as in Task 1 Step 6, pass before each commit.

**Review Focus**
- A project whose only spec is `requirements.md` with valid criteria. Expected: code edit refused, message naming `docs/specs/<feature>/design.md`; the lint ignores the file; session-start counts 0.
- A folder with both files. Expected: counted and accepted from `design.md` only.
- `ios-setup.sh . --no-cc-sdd` and `ios-setup.sh --typo`. Expected: exit 1, `error: unknown option: …`, and nothing written in the project.
- `docs/steering/roadmap.md` or `brief.md` alone, no ADR. Expected: no ADR warning.
- `--help` of both setup scripts. Expected: the whole header comment and no code line.

### Task 6: Hooks and skills read `design.md` only

**Files:**
- Modify: `plugins/harness-sdlc/hooks/scripts/{lib,session-start,lint-ears,require-spec}.sh`
- Modify: `plugins/harness-sdlc/skills/ears-spec/SKILL.md`, `plugins/harness-sdlc/skills/adr/template.md:6`
- Modify: `plugins/harness-sdlc/.claude-plugin/plugin.json` (version `0.5.0`)
- Test: `tests/{lint-ears,require-spec,session-start,workflow-docs}.test.sh`

- [ ] **Step 1: Change the tests first.**
  - `require-spec`: replace `allows_code_with_legacy_requirements_md` with `denies_code_when_the_only_spec_is_requirements_md`: same file, denied, reason contains `docs/specs/<feature>/design.md`.
  - `lint-ears`: the `lint` helper and the three `lint_doc docs/specs/x/requirements.md` cases write `design.md` instead, their lines under a `## Requirements` heading (rename `ignores_prose_citing_an_id_in_requirements_md` to `…_in_requirements_section`). Add `ignores_requirements_md`: a non-EARS criterion in `docs/specs/x/requirements.md`, exit 0, no output.
  - `session-start`: replace `counts_legacy_from_requirements_md_only` with `counts_design_md_only` (same two files, expects `login (1 criteria)`). Add `counts_nothing_from_requirements_md` (only that file, expects `login (0 criteria)`). Remove `workflow_routes_legacy_tasks_to_writing_plans`, `no_warning_about_missing_cc_sdd` and `warns_when_marked_claude_md_is_outdated`. Replace `warns_when_roadmap_exists_without_adr` with `silent_about_adrs_with_only_a_roadmap_or_a_brief`. In `silent_about_adrs_when_one_exists`, use a `design.md` instead of the roadmap, so that the ADR is what silences it. Extend `workflow_has_no_cc_sdd_commands` to refuse `cc-sdd`, `kiro`, `legacy`, `requirements.md` and `tasks.md`, any case, anywhere in the context.
  - `workflow-docs`: the ears-spec check also refuses `legacy` and `requirements.md`; add a check that `adr/template.md` names `docs/specs/<feature>/design.md` and not `requirements.md`; version `0.5.0`.
- [ ] **Step 2: Run the four files.** Expected: every new or changed expectation fails for the stated reason.
- [ ] **Step 3: Change the hooks.**
  - `lib.sh`: `is_code_file` loses `.kiro/*`; `is_spec_file` and `spec_files` know `design.md` only; `spec_criteria` loses `isdesign`: an explicit-ID line counts only inside `## Requirements` or an Acceptance Criteria block. Update the comments.
  - `session-start.sh`: count from `design.md`; the ADR warning fires on `docs/specs/*/design.md` only and its text names only those files; remove the "older harness version" check and the "Legacy route" line.
  - `lint-ears.sh`, `require-spec.sh`: header comments.
- [ ] **Step 4: Change the skills.** `ears-spec`: description, the paragraph on a legacy `requirements.md`, and the coverage check (`s="docs/specs/$f/design.md"`). `adr/template.md` line 6: `docs/specs/<feature>/design.md`.
- [ ] **Step 5: Set the version**, run the full suite and validations, commit `Read requirements from design.md only`.

### Task 7: Installers and rule files without cc-sdd

**Files:**
- Modify: `templates/{ios-setup,web-setup}.sh`, `templates/project.CLAUDE.md`, `dotfiles/CLAUDE.md`, `README.md`
- Test: `tests/{ios-setup,web-setup,install-claude-md,workflow-docs}.test.sh`

- [ ] **Step 1: Change the tests first.**
  - `ios-setup` and `web-setup`: replace `accepts_legacy_no_cc_sdd_flag` with `rejects_an_unknown_option`: for `--no-cc-sdd` and `--typo`, exit status 1, output contains `error: unknown option: <flag>`, and the project directory stays empty. Add `help_prints_the_header_only`: the output's last line is the last comment line of the header and no line starts with `set -`.
  - `install-claude-md`: the two assertions on `kiro-` become one: the installed file names neither `kiro` nor `cc-sdd`.
  - `workflow-docs`: remove `limits_brainstorming`, its three cases and `project_template_legacy_requires_adrs`. `project_template_reads_steering_everywhere` loses the parts about the legacy section and keeps the others. `has_no_cc_sdd_install` becomes `has_no_cc_sdd`: `README.md`, `dotfiles/CLAUDE.md` and `templates/project.CLAUDE.md` contain none of `cc-sdd`, `kiro`, `requirements.md`, `tasks.md` (any case).
- [ ] **Step 2: Run the four files.** Expected: the new expectations fail.
- [ ] **Step 3: Change the installers.** Remove the flag and its header comment from both; correct the line range of `--help`. `ios-setup.sh` gets the `-*)` case that `web-setup.sh` has.
- [ ] **Step 4: Change the rule files.** Remove the section "Projects set up with cc-sdd" from the three files, and in `dotfiles/CLAUDE.md` the "Legacy route" sentence with its parenthesis. In `README.md` also remove `requirements.md` from the `lint-ears.sh` row, `.kiro/` from the definition of code, and the clause saying that the SessionStart hook warns about an older `CLAUDE.md`. In `README.md` and `templates/project.CLAUDE.md`, where a removed criterion is described, say that `(removed)` may carry a reason: `(removed <reason>)`.
- [ ] **Step 5: Verify.** `grep -rniE 'cc-sdd|kiro|legacy' . --exclude-dir=.git --exclude-dir=docs --exclude-dir=.superpowers` finds only the Xcode `project.pbxproj` wording and the tests that check for absence. Full suite and validations pass. Commit `Drop the cc-sdd compatibility from the installers and rules`.
