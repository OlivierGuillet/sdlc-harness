# Remove cc-sdd from the harness

Status: approved and implemented (plugin 0.4.0).

## Intent

The harness currently writes specs with cc-sdd and does everything after the
specs with superpowers. Running both has costs:
- two tools to install and keep in step;
- cc-sdd's `design.md` and superpowers' design document drift apart;
- `npx cc-sdd` rewrites `CLAUDE.md`;
- the full cc-sdd ceremony is heavy for small features.

The parts of cc-sdd worth keeping are the EARS acceptance criteria and their
`REQ-<feature>-<N>.<M>` IDs. They give the "no code without a requirement, one
test per ID" traceability that the hooks enforce.

After this change, specs are written during superpowers `brainstorming` and keep
the EARS criteria. Every document the workflow produces lives at a path that
does not depend on the tool that wrote it (`docs/specs/<feature>/`, `docs/adr/`),
so the tooling can change again later without moving documents.

## Goals

- Remove cc-sdd from the workflow, the installers, the hooks' messages, the
  skills, the templates and the docs.
- Keep EARS criteria, stable IDs, the lint, and the rule "every ID has a test
  written first".
- Specs and plans live in `docs/specs/<feature>/`, never under
  `docs/superpowers/`.
- Write ADRs at the end of brainstorming, for each choice between real
  alternatives.
- Projects already set up with cc-sdd (Save My Ink, RK Planner) keep working
  without migration.

## Non-goals

- No migration of existing `docs/specs/<feature>/requirements.md`,
  `design.md`, `tasks.md` or `docs/steering/` files.
- No uninstall of cc-sdd skills already in a project's `.claude/skills/`.
- No change to `require-subagent`, `protect-main`, `require-superpowers` or
  `require-adr`.
- No roadmap or steering replacement. Projects that have `docs/steering/` keep
  it as reading material.

## Anti-goals

- A hook that blocks the new workflow: a spec written as described below must
  satisfy `require-spec` and `lint-ears`.
- A legacy cc-sdd spec that is suddenly rejected, or no longer counted.
- Documents written under `docs/superpowers/` in a harness project.

## Approaches considered

1. Specs at superpowers' default path,
   `docs/superpowers/specs/YYYY-MM-DD-<feature>-design.md`. This is the least
   configuration, but it ties document paths to the tool and leaves no natural
   place for UI screens.
2. **Chosen:** one folder per feature, `docs/specs/<feature>/`, holding
   `design.md` (requirements and design), `plan.md` and `ui/`. The user picked
   it so that generated document paths do not depend on superpowers. The
   global rules override superpowers' default locations. The skills allow
   this: "User preferences for plan location override this default" and "Your
   human partner's preferences override both."
3. Keep cc-sdd for large features only. This was rejected: it keeps both tools
   and the drift problem.

## The new workflow

| Phase | Tool |
|---|---|
| Requirements and design | superpowers `brainstorming`, writing `docs/specs/<feature>/design.md`, with the `harness-sdlc:ears-spec` skill for the requirements section |
| UI design (features with a user interface) | a design tool such as Claude Design, after the requirements section is approved; screens kept or linked in `docs/specs/<feature>/ui/` and referenced from `design.md` |
| Architecture decisions | `harness-sdlc:adr` skill, in `docs/adr/`, at the end of brainstorming (see ADRs) |
| Planning | superpowers `writing-plans`, writing `docs/specs/<feature>/plan.md` |
| Implementation, TDD, review, verification, finishing | superpowers, unchanged |

`<feature>` is a short kebab-case slug chosen when the folder is created. It
never changes afterwards, because test names carry it.

Work that is not a user-facing feature, such as tooling or a refactoring,
follows the same paths: `docs/specs/<topic>/design.md` and `plan.md`. Its
design doc may have no Requirements section.

## Spec format (`docs/specs/<feature>/design.md`)

The document holds what brainstorming already writes (intent, goals,
approaches, design) plus a requirements section with the same structure as
cc-sdd's, so that the lint, the ID rule and the coverage check stay unchanged:

```markdown
## Requirements

### Requirement 1: <title>

**Objective:** As a <role>, I want <capability>, so that <benefit>.

#### Acceptance Criteria

1. When <trigger>, the <system> shall <response>.
2. If <condition>, then the <system> shall <response>.
```

IDs: `docs/specs/login/design.md`, `### Requirement 2`, criterion `3.` gives
`REQ-login-2.3`.

The requirements section is approved before the rest of the design is written.
For a feature with a user interface, the screens are designed between the two.
Removed criteria are kept struck through, followed by `(removed)`. Numbers
never change once tests reference them.

## ADRs

- At the end of brainstorming, once `design.md` is approved and before
  `writing-plans`, write one ADR per choice made between real alternatives:
  - a framework or library adopted or rejected;
  - persistence;
  - networking;
  - the concurrency model;
  - module boundaries;
  - the minimum OS.
- Write the ADRs with the `harness-sdlc:adr` skill, with status `Proposed`,
  each linked from or to `design.md`. Choices local to the feature stay in
  `design.md` only.
- `require-adr` (manifest changes) is unchanged.
- The `session-start` alert ("decision documents exist but `docs/adr/` has no
  ADR"):
  - Decision documents are `docs/specs/*/design.md`. Legacy decision documents
    still count: `docs/specs/*/brief.md` and `docs/steering/roadmap.md`.
  - The message tells Claude to read those `design.md` files (and the legacy
    ones when present), then propose the ADRs.
  - The alert never looks under `docs/superpowers/`.

## Legacy cc-sdd projects

- `docs/specs/<feature>/requirements.md` keeps being linted, counted and
  accepted by `require-spec`.
- A feature that already has an approved `tasks.md` goes from `tasks.md` to
  `writing-plans`, which writes `plan.md`, with no new brainstorming. Ticking
  `tasks.md` checkboxes is no longer required.
- cc-sdd skills already installed in `.claude/skills/kiro-*` are not used.
  The project template says so, and the user may delete them.

## Decisions settled after the builder check

These are Claude's calls. The user can override them.

- **Which files hold criteria.** Only `docs/specs/*/design.md` and
  `docs/specs/*/requirements.md` are spec files. `lint-ears` and
  `require-spec` read only those, so a `plan.md` or `ui/*.md` that cites
  `[REQ-…]` IDs is never linted.
- **Legacy versus new folder.** A feature folder with a `requirements.md` is
  legacy. Its criteria are counted and covered from `requirements.md` only, and
  its `design.md` is read as cc-sdd's design (checked: no legacy `design.md` in
  Save My Ink or RK Planner has criteria headings). A folder without
  `requirements.md` takes its criteria from `design.md`.
- **Legacy features that are still open.**
  - With `tasks.md`: go straight to `writing-plans`.
  - Without `tasks.md`: brainstorming finishes the feature in place:
    - new criteria are appended to `requirements.md`;
    - design answers are written into the existing `design.md`, which is
      edited, never replaced.
  - Only new features use the single-`design.md` format.
- **`require-spec` logic is unchanged.** It still needs at least one EARS
  criterion anywhere in the project's spec files, as it did with cc-sdd. A
  fresh project therefore starts with a feature spec, not with tooling work.
  Only the message and the file list change.
- **The ADR alert condition is unchanged** ("decision documents exist and
  `docs/adr/` holds no ADR at all"). It goes quiet as soon as the project has
  its first ADR, so tooling design docs cause no lasting noise.
- `plugin.json`: remove cc-sdd from the description and keywords, along with
  the version bump.

## Changes by file

Hooks (`plugins/harness-sdlc/hooks/scripts/`):
- `require-spec.sh`: rewrite the deny message so it says to write
  `docs/specs/<feature>/design.md` during brainstorming, following the
  ears-spec skill. It must not mention cc-sdd.
- `session-start.sh`:
  - rewrite the workflow text as above;
  - per feature, count criteria in `design.md` and `requirements.md` (sum);
  - remove the "cc-sdd skills are not installed" warning;
  - rewrite the ADR alert as above;
  - in the "CLAUDE.md missing or not written by the harness" warning, remove
    the mentions of cc-sdd and `/kiro-impl`.
- `lib.sh`: `spec_files` lists only `docs/specs/*/design.md` and
  `docs/specs/*/requirements.md`. Keep the `.kiro/` exemption from
  `is_code_file`, which legacy projects may still have.
- `lint-ears.sh`: lint only those two file names under `docs/specs/`.
- Plugin version: 0.3.2 to 0.4.0.

Skills:
- `ears-spec/SKILL.md`:
  - no longer a "companion to cc-sdd";
  - specs are in `docs/specs/<feature>/design.md` (or the legacy
    `requirements.md`);
  - the coverage script reads both files;
  - update the explicit-ID sentence.
- `adr/SKILL.md`: add "at the end of brainstorming" to the triggers.

Templates:
- `lib.sh`: remove `offer_cc_sdd` and `explain_cc_sdd_failure`.
- `ios-setup.sh` and `web-setup.sh`:
  - remove the cc-sdd step and its failure exit;
  - drop `--no-cc-sdd`. It is still accepted and ignored with a note, so that
    old command lines do not fail.
- `project.CLAUDE.md`:
  - rewrite the workflow table and rules for the new workflow;
  - paths: specs and plans in `docs/specs/<feature>/`, ADRs in `docs/adr/`;
  - legacy paragraph (above);
  - Maintenance: remove the cc-sdd overwrite note;
  - keep the first-line marker.
- `install-claude-md.sh`: remove the comments about cc-sdd.

Rules and docs:
- `dotfiles/CLAUDE.md`:
  - replace the "Specs: cc-sdd, execution: superpowers" section with the new
    workflow table;
  - state the paths: specs and plans in `docs/specs/<feature>/`, never
    `docs/superpowers/`;
  - add the ADR rule at the end of brainstorming;
  - limit `brainstorming` only by the legacy-`tasks.md` case.
- Repo `CLAUDE.md`: replace the `npx cc-sdd` example of a non-interactive flag
  with another one.
- `README.md`: remove the cc-sdd install and usage text, describe the new
  workflow, paths and ADR timing, and add a short "projects set up with cc-sdd"
  note.

Tests (`tests/`):
- Update `ios-setup`, `web-setup`, `install-claude-md`, `session-start` and
  `workflow-docs` to the new behaviour:
  - no npx call;
  - `--no-cc-sdd` accepted;
  - criteria counted from `design.md`;
  - ADR alert fired by a `docs/specs/<f>/design.md` with no ADR;
  - no alert for files under `docs/superpowers/`;
  - legacy `requirements.md` still counted;
  - the brainstorming wording changed.
- New `require-spec` test: an EARS criterion in `docs/specs/<f>/design.md`
  allows a code edit.
- `lint-ears`:
  - a criterion in `design.md` is checked;
  - a `[REQ-…]` line in `plan.md` is not.
- `session-start`: a legacy folder with criteria-like lines in `design.md` is
  counted from `requirements.md` only.

## After the change (user-side, outside this repo)

Rerun `templates/install-claude-md.sh` on Save My Ink and RK Planner. Restart
their Claude sessions so they load the 0.4.0 hooks. Writing to those projects
is done only with the user's go-ahead.

## Left to the builder

- Exact wording of the docs and messages, in English.
- The test names, and how to split the changes into commits on a feature
  branch.
