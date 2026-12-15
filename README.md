# sdlc-harness

Personal SDLC harness for Claude Code, shipped as a plugin marketplace plus dotfiles.

- **Specs** with [cc-sdd](https://github.com/gotalab/cc-sdd): EARS requirements, design and tasks in `docs/specs/<feature>/`.
- **Execution** with [superpowers](https://github.com/obra/superpowers): brainstorming, plans, TDD, code review, verification.
- **Guardrails** with the `harness-sdlc` plugin: EARS and ADR skills, plus hooks that enforce them in opted-in projects.

```
.claude-plugin/marketplace.json     marketplace "harness" -> ./plugins/harness-sdlc
plugins/harness-sdlc/               the plugin (never at the repo root, see "claude.ai" below)
  .claude-plugin/plugin.json
  skills/ears-spec/                 EARS rules on top of cc-sdd, requirement ID -> test mapping
  skills/adr/                       Architecture Decision Records (docs/adr/NNNN-title.md)
  hooks/hooks.json, hooks/scripts/  guardrails, gated by the .harness marker
dotfiles/CLAUDE.md                  global rules (linked to ~/.claude/CLAUDE.md)
dotfiles/settings.json              global settings template (marketplace + enabled plugins)
dotfiles/install.sh                 links both files into ~/.claude
templates/                          per-project settings (iOS, Android, web), setup scripts, project CLAUDE.md
tests/                              bash tests for the setup scripts and hooks
```

## Install on a fresh machine

Requirements: Claude Code, `git`, `jq`, Node.js (for `npx`), Xcode 27 for iOS projects.

```bash
git clone <this repo> ~/sdlc-harness        # any location works
cd ~/sdlc-harness
dotfiles/install.sh --dry-run               # preview
dotfiles/install.sh
claude plugin marketplace add "$PWD"
claude plugin install harness-sdlc@harness
claude plugin install superpowers@claude-plugins-official
claude doctor
```

What `install.sh` does:

- backs up any existing `~/.claude/CLAUDE.md` and `~/.claude/settings.json` to `~/.claude/backups/harness-<timestamp>/`;
- links `~/.claude/CLAUDE.md` to `dotfiles/CLAUDE.md`;
- builds `dotfiles/settings.generated.json` (git-ignored) from `dotfiles/settings.json`. It replaces `${HARNESS_ROOT}` with the clone's path and deep-merges the result over your current settings, so personal keys survive. It then links `~/.claude/settings.json` to that file;
- enables this repository's versioned git hooks (`git config core.hooksPath .githooks`);
- never touches `~/.claude.json`.

The template also carries the status line (directory, git branch, model, context usage), so it follows you to every machine.

The versioned `dotfiles/settings.json` stays machine-independent: the absolute path required by a `directory` marketplace source only exists in the generated file. Re-run `install.sh` after moving the clone or editing the template. Changes Claude Code writes to `~/.claude/settings.json` land in the generated file and are kept by the merge.

## The `.harness` marker

The plugin is installed globally, so its hooks run in every project. Each hook first checks for an empty `.harness` file at the project root (`$CLAUDE_PROJECT_DIR`). Without it, the hook exits immediately and does nothing. With it, these guardrails apply:

| Hook | Event | Effect |
|---|---|---|
| `session-start.sh` | SessionStart | Signal: injects the workflow and the list of specs and ADRs; warns when cc-sdd skills or the harness `CLAUDE.md` are missing, or when discovery or design documents exist without any ADR |
| `require-superpowers.sh` | PreToolUse (Write/Edit) | **Blocks** code edits while `superpowers@claude-plugins-official` is not enabled |
| `require-spec.sh` | PreToolUse (Write/Edit) | **Blocks** code edits (tests included) until `docs/specs/` holds a valid EARS criterion |
| `require-subagent.sh` | PreToolUse (Write/Edit) | **Blocks** code edits from the main session: only subagents write code. Docs, specs, ADRs and build manifests stay editable by the main session |
| `protect-main.sh` | PreToolUse (Bash) | **Blocks** `git commit` while the branch is `main` or `master`. Push and merge are not blocked: they stay for when you ask |
| `lint-ears.sh` | PostToolUse (Write/Edit) | **Rejects** a `docs/specs/**.md` file whose acceptance criteria are not EARS |
| `require-adr.sh` | Stop | **Blocks** the end of a turn when build manifests changed and no ADR was added or updated |

"Code" means source files (`.swift`, `.kt`, `.java`, `.ts`, `.py`, …), web pages and styles included, even HTML bundled in a native app (`.html`, `.css`, `.scss`, `.sass`, `.less`, `.astro`, `.vue`, `.svelte`), outside `docs/`, `.claude/` and `.kiro/`. Manifests such as `Package.swift` or `build.gradle.kts` are not blocked by `require-spec`; `require-adr` covers them instead.

Remove `.harness` to turn the guardrails off for a project. Skills stay available everywhere.

## Add the harness to a project

Follow **one** recipe, the one that matches your project:

| Project | How | Specific to it |
|---|---|---|
| [iOS](#ios) | `templates/ios-setup.sh` does everything | `xcodebuild` and `swift` permissions, Xcode's agent skills |
| [Web](#web) | `templates/web-setup.sh` does everything | npm permissions |
| [Android](#android) | commands to run by hand | Gradle permissions, Android plugins |
| [Any project](#any-project) | commands to run by hand | nothing: for Python, Go and everything else |

The recipes assume the harness is cloned in `~/sdlc-harness`. If your clone is elsewhere, adapt the path in the commands, or create a link once: `ln -s /path/to/your/clone ~/sdlc-harness`.

They all lead to the same base: the `.harness` marker, `docs/specs/` and `docs/adr/`, the cc-sdd skills and the harness `CLAUDE.md`.

Then always start Claude Code from the directory that contains `.harness`. Started from a parent directory, Claude Code finds neither `.claude/skills/` (so `/kiro-discovery` is an unknown command) nor the project settings, and the hooks stay silent.

### The project `CLAUDE.md`

`npx cc-sdd` writes a `CLAUDE.md` that only describes cc-sdd and sends implementation to `/kiro-impl`. `templates/install-claude-md.sh` replaces it with `templates/project.CLAUDE.md`, which keeps the cc-sdd spec phases and hands implementation, debugging, review and verification to superpowers.

- **When to run it:** the iOS and web scripts run it for you; in the other recipes it is the last command. Run it again whenever cc-sdd is reinstalled or updated: the SessionStart hook warns when the file is no longer the harness one.
- **Your existing file:** a `CLAUDE.md` that differs from the template is moved to `CLAUDE.md.bak-<timestamp>` first, and the backups are added to the project's `.gitignore`. The installed file is always the template: move anything you still need from the backup into `docs/steering/`, not back into `CLAUDE.md`.
- **Where it runs:** only in a directory that contains `.harness`.

### iOS

```bash
~/sdlc-harness/templates/ios-setup.sh /path/to/project
```

It merges `templates/ios.settings.json` into `.claude/settings.json`, creates `.harness`, `docs/specs/` and `docs/adr/`, and exports Xcode's agent skills with `xcrun agent skills export --output-dir .claude/skills`. Add `--replace-skills` to refresh them after an Xcode update. It then offers to install cc-sdd and installs the harness `CLAUDE.md`. If the cc-sdd install fails, the rest of the setup still runs and the script exits with an error that gives the command to retry.

### Android

```bash
cd /path/to/project
mkdir -p .claude docs/specs docs/adr
cp ~/sdlc-harness/templates/android.settings.json .claude/settings.json   # or merge by hand
touch .harness
npx cc-sdd@latest --claude-skills --kiro-dir docs
~/sdlc-harness/templates/install-claude-md.sh .
```

The template declares the `android-skills` (`android/skills`) and `android-cli-plugin` (`android/android-cli-plugin`) marketplaces and enables `android-skills@android-skills` and `android-cli@android-cli-plugin`. Claude Code offers to install them when you trust the folder; otherwise run `claude plugin install <plugin>@<marketplace> --scope project`.

### Web

The harness does not impose a stack: `web-setup.sh` works with any framework, or none. Pick the case that matches your project.

**Stack not chosen yet.** Start from an empty directory:

```bash
mkdir my-app && cd my-app
git init -b main
~/sdlc-harness/templates/web-setup.sh .
```

Discovery and design settle the stack, an ADR records the choice, and generating the app becomes the first task of the plan. The directory is no longer empty by then: generate the app in a temporary directory and copy the result in, merging `.gitignore`. Never let a generator remove existing files (`--overwrite` in Vite): that would delete the specs and ADRs.

**Stack already chosen.** Create the app first with the generator of your framework (Next.js, Nuxt, SvelteKit, Astro, Vite, …), since most generators want an empty directory, then add the harness:

```bash
<your generator> my-app
cd my-app
git init -b main                              # skip it if the generator created the repository
~/sdlc-harness/templates/web-setup.sh .
```

In both cases, finish with the first commit and a feature branch:

```bash
git add -A && git commit -m "Set up web project with SDLC harness"
git switch -c feature/my-feature
```

Make this first commit yourself in a terminal: the `protect-main` hook refuses it to Claude.

The script merges `templates/web.settings.json` into `.claude/settings.json`, creates `.harness`, `docs/specs/` and `docs/adr/`, offers to install cc-sdd and installs the harness `CLAUDE.md`. If the cc-sdd install fails, the rest of the setup still runs and the script exits with an error that gives the command to retry. Use that command after a failure: running the script again does not retry a partly installed cc-sdd. Otherwise running it again is safe. An existing `CLAUDE.md` or `.claude/settings.json` is backed up before it changes, and `harness-sdlc` and superpowers are enabled even if the project had disabled them.

- **Permissions:** `npm test` and the `test`, `build`, `lint` and `typecheck` npm scripts run without a prompt. With pnpm, yarn or bun, add the matching rules to `.claude/settings.json`.
- **Tests:** TDD needs a test runner. If the generator does not install one, add one that fits the stack with the first feature.
- **ADRs:** `require-adr` watches `package.json`, so any uncommitted change to it, even a new script, needs a new or updated ADR. Lock files are not watched.

### Any project

```bash
touch .harness
mkdir -p docs/adr
npx cc-sdd@latest --claude-skills --kiro-dir docs     # specs in docs/specs/, steering in docs/steering/
~/sdlc-harness/templates/install-claude-md.sh .       # harness CLAUDE.md, replaces the cc-sdd one
```

Commit `.harness`, `CLAUDE.md`, `.gitignore`, `.claude/settings.json`, the cc-sdd skills and `docs/`. Do not commit the `*.bak-*` backups.

## Daily workflow

The harness chains three phases after setup: specification with cc-sdd (with UI design in the middle for features that have screens), architecture decisions, execution with superpowers. Each step leaves a deliverable in the repository.

### 1. Specification (cc-sdd)

| Step | Command | Deliverables |
|---|---|---|
| Steering (optional, once per project) | `/kiro-steering`, `/kiro-steering-custom` | `docs/steering/product.md`, `tech.md`, `structure.md`, plus any custom steering file |
| Discovery (each new piece of work) | `/kiro-discovery "idea"` | `docs/steering/roadmap.md` and one `docs/specs/<feature>/brief.md` per spec |
| Spec init | `/kiro-spec-init` | `docs/specs/<feature>/spec.json` and a `requirements.md` skeleton |
| Requirements | `/kiro-spec-requirements <feature>` | `requirements.md` with EARS acceptance criteria |
| UI design (features with a user interface) | a design tool such as Claude Design, once the requirements are approved | screens, or a link to them, in `docs/specs/<feature>/ui/`, referenced from `design.md` |
| Gap analysis (optional, existing code) | `/kiro-validate-gap <feature>` | `research.md` |
| Design | `/kiro-spec-design <feature>` | `design.md` and `research.md` |
| Design review (optional) | `/kiro-validate-design <feature>` | a verdict in the conversation, no file |
| Task breakdown | `/kiro-spec-tasks <feature>` | `tasks.md` |
| Progress (any time) | `/kiro-spec-status <feature>` | a status report, no file |

- You approve requirements, design and tasks one phase at a time.
- The `lint-ears` hook rejects a `requirements.md` whose acceptance criteria are not EARS.
- UI design sits between requirements and design: the acceptance criteria are the checklist of states to draw (empty, loading, error, disabled), and `design.md` then describes views that match agreed screens. When `design.md` already exists, check it against the screens before `/kiro-spec-tasks`. The visual language shared by all features is recorded once in `docs/steering/` with `/kiro-steering-custom`. This step is an instruction in the global rules, the project `CLAUDE.md` and the SessionStart context; no hook enforces it.
- Requirement IDs are not written in `requirements.md`. They are derived from cc-sdd's numbering: `### Requirement 2`, criterion `3.` of the `login` spec is `REQ-login-2.3`. `tasks.md` refers to it as `_Requirements: 2.3_`, and tests carry the full ID in their name. Never renumber a requirement or a criterion once a test cites it.

### 2. Architecture decisions

| When | Tool | Deliverables |
|---|---|---|
| After `/kiro-discovery` and after each `/kiro-spec-design` | `harness-sdlc:adr` skill | `docs/adr/NNNN-title.md`, one per choice made between real alternatives, `Proposed` until you accept it |
| Whenever a build manifest changes | same skill, enforced by the `require-adr` hook | a new or updated ADR |

cc-sdd never writes ADRs. The first row is an instruction given by the project `CLAUDE.md` and the SessionStart hook, not a blocking hook; the SessionStart hook also warns when discovery or design documents exist and `docs/adr/` is empty.

### 3. Execution (superpowers)

| Step | Skill | Deliverables |
|---|---|---|
| Work not covered by a cc-sdd spec | `brainstorming` only for work not covered by a cc-sdd spec: tooling, a refactoring, a small change, a design question the spec leaves open | `docs/superpowers/specs/<date>-<topic>-design.md` |
| Implementation plan | `writing-plans`, fed by `tasks.md` | `docs/superpowers/plans/<date>-<feature>.md` |
| Implementation | `test-driven-development` inside `subagent-driven-development`: an implementer subagent and a reviewer subagent per task, committing on a feature branch | tests (at least one per requirement ID, written before the code), the code, the boxes ticked in `tasks.md` |
| Bug or failing test | `systematic-debugging` | the root cause, a test that reproduces it, the fix |
| Review | `requesting-code-review` (fresh reviewer subagents, including one for the whole branch), `receiving-code-review` | an independent reviewer's report and the fixes |
| Verification | `verification-before-completion` | the test and build output that proves the result |
| Wrap-up | `finishing-a-development-branch` | the merged branch or a pull request |

- A feature with approved `requirements.md` and `design.md` skips `brainstorming` and goes straight from `tasks.md` to `writing-plans`. cc-sdd's discovery, requirements and design already did that work, and a second design document would drift from `design.md`. superpowers tends to offer `brainstorming` anyway; point Claude at `docs/specs/<feature>/` and say the spec is there.
- Four hooks guard this phase: no code edit while superpowers is not enabled, none until `docs/specs/` holds a valid EARS criterion, none from the main session, and no commit on `main` or `master`.
- The main session plans and dispatches; it does not write code. It still edits docs, specs and ADRs. In a `.harness` project, commits on a feature branch are allowed without asking (subagents commit each task); never commit on `main` or `master`; push and merge only when you ask.
- Specs, steering and ADRs written by the main session are committed on a feature branch (or a `docs/<topic>` branch), not on `main`. A merge into `main` that conflicts is finished with `git merge --continue` (a plain `git commit` on `main` is refused); squash merges are not used.
- Do not use `/kiro-impl` or `/kiro-spec-batch`. cc-sdd installs them, but this phase replaces them.

## Moving to a claude.ai marketplace later

The plugin lives in `plugins/harness-sdlc/`, not at the repo root, so the repository stays a plain multi-plugin marketplace that claude.ai can sync.

1. Push this repository to a private GitHub repo.
2. In `dotfiles/settings.json`, replace the `directory` source with
   `{ "source": "github", "repo": "<owner>/sdlc-harness" }`. The `${HARNESS_ROOT}` placeholder then disappears.
3. Either keep consuming it as a GitHub marketplace, or add it as a personal marketplace on claude.ai and register it locally with `claude plugin marketplace add --claudeai <name>`. It is then known as `claudeai-<name>`, so update the `enabledPlugins` key accordingly.
4. `claude plugin marketplace remove harness`, re-run `dotfiles/install.sh`, then `claude plugin install harness-sdlc@<new marketplace>`.

## Development

### Validation

```bash
claude plugin validate .                     # marketplace: .claude-plugin/marketplace.json and each plugin entry
claude plugin validate plugins/harness-sdlc  # plugin: plugin.json, SKILL.md frontmatter, hooks/hooks.json
```

A skill whose YAML frontmatter does not parse still loads, but silently loses its name and description, so it never triggers. Only the validator catches this.

The `.githooks/pre-commit` hook runs both commands with `--strict`, where warnings count as errors, and refuses the commit if either fails. `install.sh` enables it; on a clone where you did not run `install.sh`, enable it with `git config core.hooksPath .githooks`. Bypass it once with `git commit --no-verify`.

The "plugin directory" findings (license, icon) only concern a submission to Anthropic's public plugin directory. They do not affect the result unless you add `--profile directory`.

### Tests

```bash
for t in tests/*.test.sh; do "$t" || echo "FAILED: $t"; done
```

Plain bash, no framework. Each case runs against a temporary project directory whose name contains a space. `workflow-docs.test.sh` checks that the README, the global rules and the project template describe the same workflow steps.

### Shipping a change

- **Now (local `directory` marketplace).** Claude Code reads the plugin straight from this clone (`claude plugin list` shows `Read from: <clone>/plugins/harness-sdlc`). Edits to skills, hooks or scripts apply to the next session: no update command and no version bump needed. Changes to `dotfiles/settings.json` need `dotfiles/install.sh` again.
- **Later (GitHub or claude.ai marketplace).** Installed plugins are cached by version. Bump `version` in `plugins/harness-sdlc/.claude-plugin/plugin.json`, push, then run on each machine:

  ```bash
  claude plugin marketplace update <marketplace>
  claude plugin update harness-sdlc@<marketplace>
  ```
