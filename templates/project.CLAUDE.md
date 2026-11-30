<!-- harness-sdlc:project-claude-md -->
# Project rules (SDLC harness)

This project uses the SDLC harness: specs are written with cc-sdd, everything
after the specs is done with superpowers. Start Claude Code from this directory
(the one that contains `.harness`), otherwise the project skills and the
guardrail hooks are not loaded.

## Paths

- Steering: `docs/steering/`
- Specs: `docs/specs/<feature>/`
- Architecture Decision Records: `docs/adr/`

## Language

- Reply to the user in the language they write in.
- Code, identifiers, file names, commit messages, specs, ADRs and documentation
  are written in English.

## Workflow

| Phase | Tool |
|---|---|
| Steering (optional) | cc-sdd: `/kiro-steering`, `/kiro-steering-custom` |
| Discovery | cc-sdd: `/kiro-discovery "idea"` |
| Requirements (EARS) | cc-sdd: `/kiro-spec-init`, `/kiro-spec-requirements {feature}`, plus the `harness-sdlc:ears-spec` skill |
| UI design (features with a user interface) | a design tool such as Claude Design, after the requirements are approved; screens kept in `docs/specs/<feature>/ui/` |
| Design, task breakdown | cc-sdd: `/kiro-spec-design {feature}`, `/kiro-spec-tasks {feature}`, `/kiro-validate-*` |
| Progress | cc-sdd: `/kiro-spec-status {feature}` |
| Architecture decisions | `harness-sdlc:adr` skill, in `docs/adr/` |
| Work not covered by a cc-sdd spec | superpowers `brainstorming` only for work not covered by a cc-sdd spec |
| Planning the implementation | superpowers `writing-plans`, fed by `docs/specs/<feature>/tasks.md` |
| Implementation | superpowers `test-driven-development` inside `subagent-driven-development` (implementer subagents commit on the feature branch) |
| Bugs and failing tests | superpowers `systematic-debugging` |
| Review | reviews dispatched to fresh subagents (superpowers `requesting-code-review`), then `receiving-code-review` |
| Completion | superpowers `verification-before-completion`, then `finishing-a-development-branch` |

At the start of every task, invoke `superpowers:using-superpowers` and follow
the skills it points to.

## Rules

- Never use `/kiro-impl` or `/kiro-spec-batch`: implementation belongs to superpowers.
- The main session plans and dispatches; it does not write code (a hook
  refuses it). Docs, specs and ADRs stay editable by the main session.
- In a `.harness` project, commits on a feature branch are allowed without
  asking (subagents commit each task); never commit on `main` or `master`; push
  and merge only when the user asks.
- Specs, steering and ADRs written by the main session are committed on a
  feature branch (or a `docs/<topic>` branch), not on `main`. A merge into
  `main` that conflicts is finished with `git merge --continue` (a plain
  `git commit` on `main` is refused); squash merges are not used.
- Do not use `kiro-review`, `kiro-debug` or `kiro-verify-completion`. cc-sdd
  installs them, but review, debugging and verification go through the
  superpowers skills listed above.
- Requirements, design and tasks are approved by a human one phase at a time.
  Use `-y`, or `/kiro-spec-quick --auto`, only when the user asks for a fast track.
- When a task from `docs/specs/<feature>/tasks.md` is done and verified, tick
  its checkbox in that file. `/kiro-impl` used to do it, and
  `/kiro-spec-status` reads those checkboxes.
- A feature with a user interface gets its screens designed after its
  requirements are approved and before `/kiro-spec-design`. Use the acceptance
  criteria as the checklist of states to draw (empty, loading, error, disabled).
  Keep the screens, or a link to them, in `docs/specs/<feature>/ui/` and
  reference them from `design.md`. If `design.md` already exists, check it
  against the screens before `/kiro-spec-tasks`. The visual language shared by
  all features (colours, type, spacing, components) is recorded once in
  `docs/steering/` with `/kiro-steering-custom`.
- Do not run `brainstorming` for a feature that has approved `requirements.md`
  and `design.md`: go straight from `tasks.md` to `writing-plans`. cc-sdd's
  discovery, requirements and design already did that work, and a second design
  document in `docs/superpowers/specs/` would drift from `design.md`. Keep
  `brainstorming` for tooling, a refactoring, a small change, or a design
  question the spec leaves open; in that last case, write the answer back into
  `design.md` (and an ADR when it is a choice between real alternatives).
- Each acceptance criterion has the ID `REQ-<feature>-<N>.<M>` (requirement N,
  criterion M). Every ID gets at least one test that carries it in its name,
  written before the code.
- A change to a dependency, a build manifest or the architecture needs an ADR.
- After `/kiro-discovery` and after each `/kiro-spec-design`, write one ADR per choice made between real alternatives
  (framework or library adopted or rejected, persistence, networking,
  concurrency model, module boundaries, minimum OS), with the
  `harness-sdlc:adr` skill. cc-sdd records these choices in `roadmap.md`,
  `brief.md` and `design.md` but never writes ADRs. Do it before ending the
  turn, with status `Proposed` until the user accepts, and link each ADR to the
  document that made the choice.
- When a harness hook blocks, fix the cause (write the spec, the ADR, the EARS
  sentence). Never work around a hook.

## Steering

For spec and implementation work, load `product.md`, `tech.md` and
`structure.md` from `docs/steering/` when they exist. Load other steering files
only when they are relevant to the task.

## Maintenance

This file is installed by the harness (`templates/install-claude-md.sh` in the
sdlc-harness clone). Running `npx cc-sdd` again may overwrite it; run the
install script again afterwards. Keep the first line: the harness uses it to
recognise the file. Do not edit this file by hand: the install script replaces
it (after a backup) whenever it differs from the template. Put project-specific
rules in `docs/steering/` or change the template in the harness.
