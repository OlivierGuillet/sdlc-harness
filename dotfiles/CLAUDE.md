# Global rules (sdlc-harness)

These rules apply to every project. Project `CLAUDE.md` files may add to them.

## Language and naming

- Code, identifiers, file names, commit messages, specs, ADRs and documentation are written in English.
- Reply to me in the language I write in.

## Superpowers is mandatory

- At the start of every task, invoke the `superpowers:using-superpowers` skill and follow the skills it points to. Do not skip a skill because the task "looks simple".
- Execution always goes through superpowers:
  - `brainstorming` only for work not covered by a cc-sdd spec (tooling, a refactoring, a small change, a design question the spec leaves open). A feature with approved `requirements.md` and `design.md` goes straight from `tasks.md` to `writing-plans`: cc-sdd's discovery, requirements and design already did that work, and a second design document would drift from the first;
  - `writing-plans`, then `subagent-driven-development`: an implementer subagent per task, a reviewer subagent per task, and a fresh subagent for the whole-branch review. In a `.harness` project, never implement or review in the main session;
  - `test-driven-development` for every behaviour change: red, green, refactor;
  - `systematic-debugging` for any bug or failing test;
  - `requesting-code-review` / `receiving-code-review` before merging;
  - `verification-before-completion` before claiming anything is done;
  - `finishing-a-development-branch` to wrap up.

## Specs: cc-sdd, execution: superpowers

| Phase | Tool |
|---|---|
| Steering, discovery | cc-sdd: `/kiro-steering`, `/kiro-discovery` |
| Requirements (EARS) | cc-sdd: `/kiro-spec-init`, `/kiro-spec-requirements`, plus the `harness-sdlc:ears-spec` skill |
| UI design (features with a user interface) | a design tool such as Claude Design, after the requirements are approved; screens kept or linked in `docs/specs/<feature>/ui/` and referenced from `design.md` |
| Design, task breakdown | cc-sdd: design and tasks skills, `/kiro-validate-*` |
| Architecture decisions | `harness-sdlc:adr` skill, in `docs/adr/` |
| Planning the implementation | superpowers `writing-plans`, fed by `docs/specs/<feature>/tasks.md` |
| Implementation, TDD, review, verification | superpowers |

- cc-sdd is installed per project with `npx cc-sdd@latest --claude-skills --kiro-dir docs`, so specs live in `docs/specs/<feature>/` and steering in `docs/steering/`.
- Never use `/kiro-impl` or `/kiro-spec-batch`: implementation belongs to superpowers.
- cc-sdd never writes ADRs. After `/kiro-discovery` and after each `/kiro-spec-design`, write one ADR per choice made between real alternatives (framework or library adopted or rejected, persistence, networking, concurrency model, module boundaries, minimum OS) with the `harness-sdlc:adr` skill, before ending the turn. Status stays `Proposed` until I accept it.
- Each acceptance criterion has the ID `REQ-<feature>-<N>.<M>` (requirement N, criterion M). Every ID gets at least one test that carries it in its name, written before the code.

## Harness guardrails

- A project opts in with an empty `.harness` file at its root. Only then do the `harness-sdlc` hooks enforce the rules below; elsewhere they do nothing.
- In a `.harness` project:
  - code edits are refused until superpowers is enabled and `docs/specs/` contains an EARS requirement;
  - spec files with non-EARS acceptance criteria are rejected right after writing;
  - code edits from the main session are refused (subagents write code);
  - commits on `main` or `master` are refused;
  - a turn cannot end with changed build manifests (`Package.swift`, `project.xcproj` (Xcode 27+), `project.pbxproj` (legacy), Gradle files, `package.json`, …) and no new or updated ADR.
- When a hook blocks, fix the cause (write the spec, the ADR, the EARS sentence). Never work around a hook or disable it without asking me.

## General

- Never commit or push unless I ask. In a `.harness` project, commits on a feature branch are allowed without asking (subagents commit each task); never commit on `main` or `master`; push and merge only when I ask. Never write secrets, tokens or machine-specific absolute paths into versioned files.
- Ask before writing outside the current project directory.
