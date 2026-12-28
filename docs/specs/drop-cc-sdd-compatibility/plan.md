# Drop cc-sdd Compatibility Implementation Plan: steps 1 and 2

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Accept a reason in a removed criterion (harness 0.4.1), then give every feature of Save My Ink a single spec file, `design.md`.

**Architecture:** Task 1 changes one regular expression in the hooks' `lib.sh`, on branch `feat/removal-reason` of this repository. Tasks 2 and 3 change only documents and skills in the Save My Ink repository, on its branch `docs/single-spec-file`. Steps 3 to 5 of the design are planned later: they wait for the RK Planner session to finish and for both migrations.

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
