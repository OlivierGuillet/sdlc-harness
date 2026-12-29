<!-- harness-sdlc:project-claude-md -->
# Project rules (SDLC harness)

This project uses the SDLC harness: specs, design and plans are written with superpowers, and everything after the plan is done with superpowers too. Start Claude Code from this directory (the one that contains `.harness`), otherwise the project skills and the guardrail hooks are not loaded.

## Paths

- Specs and plans: `docs/specs/<feature>/`, holding `design.md`, `plan.md` and `ui/`
- Architecture Decision Records: `docs/adr/`
- Project-wide guidance (optional): `docs/steering/`, when it exists
- Never write documents under `docs/superpowers/`: the paths above override superpowers' defaults, so that document locations do not depend on the tool that wrote them.
- `<feature>` is a short kebab-case slug chosen when the folder is created. It never changes afterwards, because test names carry it.
- Work that is not a user-facing feature (tooling, a refactoring) follows the same paths, `docs/specs/<topic>/design.md` and `plan.md`; its design document may have no Requirements section.

## Language

- Reply to the user in the language they write in.
- Code, identifiers, file names, commit messages, specs, ADRs and documentation are written in English.

## Workflow

| Phase | Tool |
|---|---|
| Requirements (EARS) | superpowers `brainstorming`, writing the `## Requirements` section of `docs/specs/<feature>/design.md` first, with the `harness-sdlc:ears-spec` skill |
| UI design (features with a user interface) | a design tool such as Claude Design, after the requirements section is approved; screens kept or linked in `docs/specs/<feature>/ui/` and referenced from `design.md` |
| Design | superpowers `brainstorming`, writing the rest of `docs/specs/<feature>/design.md` |
| Architecture decisions | `harness-sdlc:adr` skill, in `docs/adr/`, at the end of brainstorming |
| Planning the implementation | superpowers `writing-plans`, writing `docs/specs/<feature>/plan.md` |
| Implementation | superpowers `test-driven-development` inside `subagent-driven-development` (implementer subagents commit on the feature branch) |
| Bugs and failing tests | superpowers `systematic-debugging` |
| Review | reviews dispatched to fresh subagents (superpowers `requesting-code-review`), then `receiving-code-review` |
| Completion | superpowers `verification-before-completion`, then `finishing-a-development-branch` |

At the start of every task, invoke `superpowers:using-superpowers` and follow the skills it points to.

## Rules

- When `docs/steering/` exists, load the files that are relevant to the task (product, tech, structure, or any custom steering file) before brainstorming or planning.
- Requirements, then design, then the plan are each approved by the user before the next one starts. The requirements section of `design.md` is approved before the rest of the design is written.
- Spec format: `design.md` holds the intent, goals, approaches and design, plus a `## Requirements` section made of `### Requirement <N>: <title>` blocks, each with an `#### Acceptance Criteria` list of numbered EARS criteria. A criterion that is removed is kept struck through, followed by `(removed)` or `(removed <reason>)`: numbers never change once tests reference them.
- The first code edit of a project needs at least one EARS criterion somewhere in `docs/specs/`, so a new project starts with a feature spec, not with tooling.
- Each acceptance criterion has the ID `REQ-<feature>-<N>.<M>` (requirement N, criterion M). Every ID gets at least one test that carries it in its name, written before the code.
- The main session plans and dispatches; it does not write code (a hook refuses it). Docs, specs and ADRs stay editable by the main session.
- In a `.harness` project, commits on a feature branch are allowed without asking (subagents commit each task); never commit on `main` or `master`; push and merge only when the user asks.
- Specs, plans and ADRs written by the main session are committed on a feature branch (or a `docs/<topic>` branch), not on `main`. A local merge into `main` that the user asks for and that conflicts is finished with `git merge --continue` (a plain `git commit` on `main` is refused); squash merges are not used.
- `main` moves on the remote through pull requests, opened and merged only when the user asks: the pre-push hook refuses direct pushes to `main` and `master`.
- Never pass `--no-verify` to `git push` unless the user asks for that bypass explicitly. When a push of `main` is refused, report the refusal and propose a pull request.
- When the project has `scripts/check.sh`, it is the entry point for formatting, lint and tests: edited files are formatted by a hook, and `scripts/check.sh fast` runs at the end of each turn and blocks it when it fails. Run it instead of calling the tools one by one.
- A feature with a user interface gets its screens designed after its requirements section is approved and before the rest of the design is written. Use the acceptance criteria as the checklist of states to draw (empty, loading, error, disabled). Keep the screens, or a link to them, in `docs/specs/<feature>/ui/` and reference them from `design.md`. The visual language shared by all features (colours, type, spacing, components) is recorded once in `docs/steering/`, not per feature. If the design already exists, check it against the screens before `writing-plans`.
- At the end of brainstorming, once `design.md` is approved and before `writing-plans`, write one ADR per choice made between real alternatives (framework or library adopted or rejected, persistence, networking, concurrency model, module boundaries, minimum OS) with the `harness-sdlc:adr` skill, before ending the turn. Status stays `Proposed` until the user accepts it; link each ADR to or from `design.md`. Choices local to the feature stay in `design.md` only.
- A change to a dependency, a build manifest or the architecture needs an ADR.
- When a harness hook blocks, fix the cause (write the spec, the ADR, the EARS sentence). Never work around a hook.

## Maintenance

This file is installed by the harness (`templates/install-claude-md.sh` in the sdlc-harness clone). Keep the first line: the harness uses it to recognise the file. Do not edit this file by hand: the install script replaces it (after a backup) whenever it differs from the template. Put project-specific rules in `docs/steering/` or change the template in the harness.
