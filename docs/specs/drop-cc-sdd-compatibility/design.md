# Migrate the last cc-sdd projects, then drop the compatibility code

Status: approved and implemented on 2026-12-28 (harness 0.5.0).

## Intent

Harness 0.4.0 no longer uses cc-sdd but still supports projects set up with it:
two spec file names, a `tasks.md` route, legacy sections in every rule file, an
ignored installer flag, and tests for all of it. Only two projects need this:
Save My Ink and RK Planner. Migrating their documents once is cheaper than
carrying the compatibility in the hooks and in every session's context.

## Goals

- Every feature of both projects has one spec file,
  `docs/specs/<feature>/design.md`, holding its requirements and its design.
- No acceptance criterion changes: same text, same number, same ID, same order.
- The harness reads, documents and tests only that format.

## Non-goals

- No rewriting, shortening or restructuring of the specs. Text moves verbatim.
- No removal of `research.md`, `brief.md`, `tasks.md`, `ui/` or the device and
  import records. The harness ignores them.
- No move of the executed plans in `docs/superpowers/plans/`. They are history;
  new plans go to `docs/specs/<feature>/plan.md`.
- No change to `docs/steering/`, which stays in use.
- No change to how removed criteria are counted.

## Anti-goals

- A criterion lost, renumbered or no longer linted.
- A project left in a state where the hooks refuse all code edits.
- Interfering with work in progress in RK Planner.

## Approaches

1. **Chosen: merge the essentials.** `requirements.md` moves into `design.md`;
   `spec.json` and the `kiro-*` skills go; the other files stay as archives,
   and each finished `tasks.md` says so in its first lines.
2. Clean everything: also delete `research.md`, `brief.md` and `tasks.md`. It
   simplifies the harness no further, removes evidence that ADRs cite
   (measurements, formulas, sources), and leaves about 145 more mentions to
   reword.
3. Make `requirements.md` an official file next to `design.md`. No migration,
   but it reverses the single-document decision of the previous design.

## Facts established by the study (2026-12-28)

- 8 features: `document-capture`, `ink-saver-printing`, `ink-saver-processing`
  (Save My Ink); `character-core`, `equipment-planner`, `game-data-pipeline`,
  `implant-designer`, `perk-planner` (RK Planner).
- A simulated merge of all 8, read with the hooks' own `spec_criteria` and with
  the ID rule of the coverage script, gave identical criteria and IDs (530 in
  total) and no duplicated `##` heading. The longest result has about 1,500
  lines.
- Both projects run the hooks straight from this clone (`claude plugin list`:
  version 0.4.0, "Read from" this directory), whatever version
  `installed_plugins.json` records. No plugin update is needed after a change,
  but **a change in the working tree is live in every project at once, on any
  branch, before any merge**. `~/.claude/CLAUDE.md` is a symlink to
  `dotfiles/CLAUDE.md` and behaves the same way.
- Every task of Save My Ink is done. RK Planner has 4 open leaf tasks, all
  manual checks by the project owner: `equipment-planner` 4.3,
  `game-data-pipeline` 14.2, `implant-designer` 5.3, `perk-planner` 6.3.
- RK Planner's `feat/equipment-planner` contains every other local branch, and
  a session was committing to it during the study. The numbers above must be
  measured again at migration time.
- **4 criteria of RK Planner are refused by `lint-ears` today**
  (`character-core` 3, `game-data-pipeline` 1). They are correctly struck
  through but give a reason: `~~…~~ (removed 2026-12-24: <reason>)`. The hook
  accepts only a bare `(removed)`, so any edit to those two files is rejected.
- Three RK Planner tests read `requirements.md` by path:
  `packages/{app,engine,pipeline}/test/coverage.test.ts`. Their parser,
  `criterionIds`, works on headings and is not tied to the file name. It skips
  struck criteria, so the expected counts in the tests do not change: only the
  path does. `engine` covers `character-core`, `pipeline` covers
  `game-data-pipeline`, `app` covers the three others.
- Each project has 17 `kiro-*` skill directories, 33 tracked files in all.
- About 60 mentions of `requirements.md` exist in the documents, 25 of them in
  ADRs. None has a line number or an anchor. At least 20 name `design.md` on
  the same line.

## Merged document

```markdown
# <feature>

<every ## section of requirements.md, verbatim, in its order:
 Project Description, Introduction, Boundary Context, Terms, Requirements>

<every ## section of design.md, verbatim, in its order:
 Overview, Boundary Commitments, Architecture, …>
```

- The two `#` titles are replaced by one. Text between a `#` title and the
  first `##` is kept, at the start of its half.
- Inside the merged text, "`requirements.md`" and "this document" references
  that no longer make sense are reworded; criteria are never touched.

## Steps

The order matters: the harness changes last, because 0.5.0 would refuse code
edits in a project that is not migrated. Because the hooks are read live from
this clone, step 4 is not even started (no edit, no branch checked out here)
before both migrations are in place. Sessions already open keep the
`CLAUDE.md` they loaded, so they are restarted after steps 2, 3 and 5.

### Step 1: harness 0.4.1, accept a removal reason

`is_ears` accepts `(removed)` or `(removed <reason>)` after a sentence struck
through as a whole. The reason may contain parentheses. `(removed)` without a
strike, a partial strike, and text after the closing parenthesis are still
refused. The `ears-spec` skill and the lint message show both forms.

This is needed first: the merged `design.md` of two features would otherwise
be refused by the hook.

### Step 2: Save My Ink, on branch `docs/single-spec-file`

1. Merge the 3 features. `git rm` their `requirements.md` and `spec.json`.
2. Update the mentions (see below).
3. Add the archive note to the 3 `tasks.md`.
4. `git rm` the 17 `.claude/skills/kiro-*` directories. The other skills stay.
5. Commit the `CLAUDE.md` already installed.

### Step 3: RK Planner, on a branch from the current work branch

Starts only when the user says the running session is finished and the working
tree is clean. Same as step 2 for the 5 features, plus:

- the three `coverage.test.ts` read `design.md`; a subagent makes this code
  change, and the whole suite and the type check pass;
- the comment in `packages/app/src/perks/train.ts` already cites `design.md`
  and stays;
- the 4 `tasks.md` with an open manual check get a note naming that check
  instead of the "finished" note;
- the harness `CLAUDE.md` is installed. Until then RK Planner's sessions get the
  old `/kiro-*` rules from `CLAUDE.md` and the new workflow from the hook.

### Step 4: harness 0.5.0, drop the compatibility

Only after both migrations are merged into the branch each project works on.

- `lib.sh`: `is_spec_file` and `spec_files` know only
  `docs/specs/<feature>/design.md`. `spec_criteria` loses the
  `requirements.md` case. The `.kiro/` exemption goes.
- `session-start.sh`: count from `design.md` only. Remove the legacy route and
  the `/kiro-spec` check on `CLAUDE.md`. The ADR alert fires on
  `docs/specs/*/design.md` only; `brief.md` and `roadmap.md` no longer count.
- `lint-ears.sh`, `require-spec.sh`: comments and messages.
- `ears-spec` skill and its coverage script: `design.md` only.
- `adr/template.md`: cites `design.md`. It still says `requirements.md`, an
  oversight of 0.4.0.
- `ios-setup.sh`, `web-setup.sh`: remove `--no-cc-sdd`. `web-setup.sh` then
  refuses it as an unknown option. `ios-setup.sh` has no such check and would
  take it for the project path, so it gets the same check.
- `project.CLAUDE.md`, `dotfiles/CLAUDE.md`, `README.md`: remove the sections
  "Projects set up with cc-sdd" and every legacy clause.
- Tests: remove the legacy cases; add one showing that a project with only a
  `requirements.md` is refused with the message that names `design.md`.

Afterwards `grep -rniE 'cc-sdd|kiro|legacy'` outside `docs/` finds only the
"`project.pbxproj` (legacy)" wording about Xcode and the tests that check for
absence.

### Step 5: reinstall `CLAUDE.md` in both projects

The template changed in step 4. Run `install-claude-md.sh` on both, commit on
a branch, and restart the open sessions.

## Mentions of `requirements.md`

- `docs/specs/<f>/requirements.md` becomes `docs/specs/<f>/design.md`. REQ IDs
  next to it stay.
- When the same line already names that `design.md`, the two are merged into
  one mention, keeping both parentheses.
- "If a screen and `requirements.md` disagree, the requirements win" becomes
  "the Requirements section of `design.md`".
- This applies to ADRs, `ui/README.md`, briefs, steering and other records. In
  ADRs only the path changes, never the decision, its date or its status.
- Executed plans in `docs/superpowers/plans/` and finished `tasks.md` are left
  as they are: they describe the files as they were.

## Archive note

First lines of each `tasks.md`, under its title:

> Archive: this feature was planned with cc-sdd and its tasks are done. New
> work goes through `docs/specs/<feature>/plan.md` (created when needed).

With an open manual check:

> Archive: only task <N.M>, a manual check by the project owner, is still open.
> New work goes through `docs/specs/<feature>/plan.md`.

## Checks

For each feature, before deleting `requirements.md`:

1. The list of criteria, text and number, extracted from the old file is
   identical to the one extracted from the new file.
2. Every line of both old files is in the new one, except the `#` titles and
   the reworded references, which are listed in the report.
3. `lint-ears` accepts the new file.

For each project:

4. `session-start` reports the same number of criteria per feature as before,
   and no warning.
5. `git grep requirements.md` finds only the plans and the archived `tasks.md`.
6. The project's tests pass (RK Planner). Save My Ink has no code change.

An independent reviewer reads each project's diff and the harness diff.

## Going back

Each step is its own branch. Before step 4, undoing a migration is a revert in
one project. After step 4, an old commit checked out in a project still works
for reading, but the hooks refuse code edits there because its criteria are in
`requirements.md`. The refusal message says where they are expected.

## Left to the builder

- How the merge is scripted, and the wording of reworded references.
- How the changes are split into commits on each branch.
