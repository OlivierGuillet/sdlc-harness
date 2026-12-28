# Global rules (sdlc-harness)

These rules apply to every project. Project `CLAUDE.md` files may add to them.

## Language and naming

- Code, identifiers, file names, commit messages, specs, ADRs and documentation are written in English.
- Reply to me in the language I write in.

## Superpowers is mandatory

- At the start of every task, invoke the `superpowers:using-superpowers` skill and follow the skills it points to. Do not skip a skill because the task "looks simple".
- Execution always goes through superpowers:
  - `brainstorming` for every new piece of work (a feature, tooling, a refactoring, a small change, a design question), writing `docs/specs/<feature>/design.md`;
  - `writing-plans`, then `subagent-driven-development`: an implementer subagent per task, a reviewer subagent per task, and a fresh subagent for the whole-branch review. In a `.harness` project, never implement or review in the main session;
  - `test-driven-development` for every behaviour change: red, green, refactor;
  - `systematic-debugging` for any bug or failing test;
  - `requesting-code-review` / `receiving-code-review` before merging;
  - `verification-before-completion` before claiming anything is done;
  - `finishing-a-development-branch` to wrap up.

## Workflow: specs and plans with superpowers

| Phase | Tool |
|---|---|
| Requirements (EARS) | superpowers `brainstorming`, writing the `## Requirements` section of `docs/specs/<feature>/design.md` first, with the `harness-sdlc:ears-spec` skill |
| UI design (features with a user interface) | a design tool such as Claude Design, after the requirements section is approved; screens kept or linked in `docs/specs/<feature>/ui/` and referenced from `design.md` |
| Design | superpowers `brainstorming`, writing the rest of `docs/specs/<feature>/design.md` |
| Architecture decisions | `harness-sdlc:adr` skill, in `docs/adr/`, at the end of brainstorming |
| Planning the implementation | superpowers `writing-plans`, writing `docs/specs/<feature>/plan.md` |
| Implementation, TDD, review, verification | superpowers |

- Paths: specs and plans in `docs/specs/<feature>/` (`design.md`, `plan.md`, `ui/`), ADRs in `docs/adr/`. Never write documents under `docs/superpowers/`: these paths override superpowers' defaults, so that document locations do not depend on the tool that wrote them.
- `<feature>` is a short kebab-case slug chosen when the folder is created. It never changes afterwards, because test names carry it. Work that is not a user-facing feature (tooling, a refactoring) follows the same paths; its design document may have no Requirements section.
- When `docs/steering/` exists, load the files that are relevant to the task.
- At the end of brainstorming, once `design.md` is approved and before `writing-plans`, write one ADR per choice made between real alternatives (framework or library adopted or rejected, persistence, networking, concurrency model, module boundaries, minimum OS) with the `harness-sdlc:adr` skill, before ending the turn. Status stays `Proposed` until I accept it; link each ADR to or from `design.md`. Choices local to the feature stay in `design.md` only.
- Each acceptance criterion has the ID `REQ-<feature>-<N>.<M>` (requirement N, criterion M). Every ID gets at least one test that carries it in its name, written before the code.

## Harness guardrails

- A project opts in with an empty `.harness` file at its root. Only then do the `harness-sdlc` hooks enforce the rules below; elsewhere they do nothing.
- In a `.harness` project:
  - code edits are refused until superpowers is enabled and `docs/specs/` contains an EARS requirement;
  - spec files with non-EARS acceptance criteria are rejected right after writing;
  - code edits from the main session are refused (subagents write code);
  - commits on `main` or `master` are refused;
  - a turn cannot end with changed build manifests (`Package.swift`, `project.xcproj` (Xcode 27+), `project.pbxproj` (legacy), Gradle files, `package.json`, …) and no new or updated ADR;
  - when the project has `scripts/check.sh`, it is the entry point for formatting, lint and tests: edited files are formatted by a hook, and `scripts/check.sh fast` runs at the end of each turn and blocks it when it fails. Run it instead of calling the tools one by one;
  - `main` moves on the remote through pull requests, opened and merged only when I ask: the pre-push hook refuses direct pushes to `main` and `master`.
- Never pass `--no-verify` to `git push` unless I ask for that bypass explicitly. When a push of `main` is refused, report the refusal and propose a pull request.
- When a hook blocks, fix the cause (write the spec, the ADR, the EARS sentence). Never work around a hook or disable it without asking me.

## General

- Never commit or push unless I ask. In a `.harness` project, commits on a feature branch are allowed without asking (subagents commit each task); never commit on `main` or `master`; push and merge only when I ask. Never write secrets, tokens or machine-specific absolute paths into versioned files.
- Ask before writing outside the current project directory.
