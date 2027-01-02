# sdlc-harness

Personal SDLC harness for Claude Code, shipped as a plugin marketplace plus dotfiles. It works in a project of any kind, in any language, and needs no project template:

- **Specs and plans** with [superpowers](https://github.com/obra/superpowers) `brainstorming` and `writing-plans`: EARS requirements and design in `docs/specs/<feature>/design.md`, the plan in `docs/specs/<feature>/plan.md`.
- **Execution** with superpowers: TDD, subagent-driven development, code review, verification.
- **Guardrails** with the `harness-sdlc` plugin: EARS and ADR skills, plus hooks that enforce them in opted-in projects. When a project has an executable `scripts/check.sh`, hooks also run its formatter, lint and tests.

To [add it to a project](#add-the-harness-to-a-project), you need nothing else. For Android and iOS, this repository also offers two optional parts:

- **A project template**: one command creates an [Android](#create-an-android-project) or an [iOS](#create-an-ios-project) project with its checks, its CI and the harness in place.
- **Shared CI workflows**, which the created projects call from GitHub Actions: one for [Android](#the-shared-android-workflow), one for [iOS](#the-shared-ios-workflow). They can also send the coverage and the quality measures of a project to [Sonar](#sonar).

```
.claude-plugin/marketplace.json     marketplace "harness" -> ./plugins/harness-sdlc
plugins/harness-sdlc/               the plugin (never at the repo root, see "claude.ai" below)
  .claude-plugin/plugin.json
  skills/ears-spec/                 EARS rules for the requirements section, requirement ID -> test mapping; coverage.sh lists the IDs without a test
  skills/adr/                       Architecture Decision Records (docs/adr/NNNN-title.md)
  hooks/hooks.json, hooks/scripts/  guardrails, gated by the .harness marker
dotfiles/CLAUDE.md                  global rules (linked to ~/.claude/CLAUDE.md)
dotfiles/settings.json              global settings template (marketplace + enabled plugins)
dotfiles/install.sh                 links both files into ~/.claude
templates/                          per-project settings (iOS, Android, web), setup scripts, project CLAUDE.md
  templates/ios-setup.sh, templates/android-setup.sh, templates/web-setup.sh
  templates/githooks/pre-push       git hook that the setup scripts install in projects
new-project.sh                      creates an Android or iOS project from the template
connect-sonar.sh                    connects one of these projects to Sonar
copier.yml                          the questions of the template
project/android/, project/ios/      the files of the template, for each platform
.github/workflows/android-ci.yml    the CI workflow that the Android projects share
.github/workflows/ios-quality.yml   the one that the iOS projects share
.github/workflows/ci.yml            the CI of this repository
ci/                                 the security checks and the Sonar analysis that the shared workflows run
tests/                              bash tests; those in tests/android/ and tests/ios/ build generated projects
```

## Install on a fresh machine

Requirements: Claude Code, `git`, `jq`, Node.js (web projects), Xcode 27 for iOS projects.

```bash
git clone https://github.com/OlivierGuillet/sdlc-harness.git ~/sdlc-harness   # any location works
cd ~/sdlc-harness
dotfiles/install.sh --dry-run               # preview
dotfiles/install.sh
claude plugin marketplace add OlivierGuillet/sdlc-harness
claude plugin install harness-sdlc@harness
claude plugin install superpowers@claude-plugins-official
claude doctor
```

`install.sh` ends by printing these plugin commands, next to the ones for a machine that already had the harness. Claude Code registers the `claude-plugins-official` marketplace the first time it starts in a terminal. If the superpowers install does not find it, run `claude plugin marketplace add anthropics/claude-plugins-official` and try again.

The plugin is then read from GitHub. The clone is still needed for the linked `CLAUDE.md`, `install.sh`, `new-project.sh` and the setup scripts in `templates/`.

What `install.sh` does:

- backs up any existing `~/.claude/CLAUDE.md` and `~/.claude/settings.json` to `~/.claude/backups/harness-<timestamp>/`;
- links `~/.claude/CLAUDE.md` to `dotfiles/CLAUDE.md`;
- builds `dotfiles/settings.generated.json` (git-ignored) from `dotfiles/settings.json`. It deep-merges the template over your current settings, so personal keys survive, and replaces the source of the `harness` marketplace with the GitHub one. It then links `~/.claude/settings.json` to that file;
- enables this repository's versioned git hooks (`git config core.hooksPath .githooks`);
- never touches `~/.claude.json`.

The template also carries the status line (directory, git branch, model, context usage), so it follows you to every machine.

Re-run `install.sh` after moving the clone or editing `dotfiles/settings.json`. Changes Claude Code writes to `~/.claude/settings.json` land in the generated file and are kept by the merge.

### Move an existing machine to the GitHub marketplace

Up to version 0.5.0 the marketplace was a local folder. Move only once the release is on `main` on GitHub: the update installs what is there, so before that it is a downgrade. On a machine set up that way:

```bash
cd ~/sdlc-harness
git pull
dotfiles/install.sh
claude plugin marketplace add OlivierGuillet/sdlc-harness   # replaces the folder and keeps the plugins installed
claude plugin update harness-sdlc@harness
# restart Claude Code
```

`claude plugin update` acts on one installation at a time. Repeat it from each project where the plugin is installed at project scope.

Then check: `claude plugin marketplace list` shows the GitHub source, and `claude plugin list` shows version 0.6.0 or later. To go back to the folder: `claude plugin marketplace add <path of the clone>`.

To give an existing project the pre-push hook and the marketplace declaration, run its setup script again.

## The `.harness` marker

The plugin is installed globally, so its hooks run in every project. Each hook first checks for an empty `.harness` file at the project root (`$CLAUDE_PROJECT_DIR`). Without it, the hook exits immediately and does nothing. With it, these guardrails apply:

| Hook | Event | Effect |
|---|---|---|
| `session-start.sh` | SessionStart | Signal: injects the workflow and the list of specs and ADRs; tells Claude to use `scripts/check.sh fast` when the project has an executable `scripts/check.sh`; warns when the harness `CLAUDE.md` is missing, when design documents exist without any ADR, or when `.githooks/pre-push` is not active in this clone |
| `require-superpowers.sh` | PreToolUse (Write/Edit) | **Blocks** code edits while `superpowers@claude-plugins-official` is not enabled |
| `require-spec.sh` | PreToolUse (Write/Edit) | **Blocks** code edits (tests included) until `docs/specs/` holds a valid EARS criterion |
| `require-subagent.sh` | PreToolUse (Write/Edit) | **Blocks** code edits from the main session: only subagents write code. Docs, specs, ADRs and build manifests stay editable by the main session |
| `protect-main.sh` | PreToolUse (Bash) | **Blocks** `git commit` while the branch is `main` or `master`. It does not look at pushes and merges, which Claude does only when you ask; direct pushes to `main` are refused by the [pre-push hook](#the-pre-push-hook) |
| `lint-ears.sh` | PostToolUse (Write/Edit) | **Rejects** a `docs/specs/<feature>/design.md` whose acceptance criteria are not EARS |
| `format-file.sh` | PostToolUse (Write/Edit) | Formats the edited file with `scripts/check.sh format` and reports a formatter error to Claude. Only in a project that has an executable `scripts/check.sh` |
| `require-adr.sh` | Stop | **Blocks** the end of a turn when build manifests changed and no ADR was added or updated |
| `check-fast.sh` | Stop, SubagentStop | **Blocks** the end of a turn or of a subagent's run when `scripts/check.sh fast` fails. Only in a project that has an executable `scripts/check.sh` |

"Code" means source files (`.swift`, `.kt`, `.java`, `.ts`, `.py`, …), web pages and styles included, even HTML bundled in a native app (`.html`, `.css`, `.scss`, `.sass`, `.less`, `.astro`, `.vue`, `.svelte`), outside `docs/` and `.claude/`. Manifests such as `Package.swift` or `build.gradle.kts` are not blocked by `require-spec`; `require-adr` covers them instead.

Remove `.harness` to turn the guardrails off for a project. Skills stay available everywhere.

## The check script

A project can provide one entry point for its formatter, lint and tests: an executable file `scripts/check.sh` at its root. The project owns it, and the setup scripts do not install one. A project made from the template, for [Android](#create-an-android-project) or [iOS](#create-an-ios-project), already has one. Any project can write its own, in any language, as long as it follows this contract:

| Call | Does | Exit status |
|---|---|---|
| `scripts/check.sh format [file…]` | reformats the given files in place, ignoring those it does not handle; without a file, the whole checkout | 0, or non-zero when a file cannot be formatted |
| `scripts/check.sh fast` | lint and unit tests | 0 when everything passes |
| `scripts/check.sh full` | everything; for a CI or by hand, the harness never calls it | 0 when everything passes |

**Warning:** a project that already has an executable `scripts/check.sh` with another meaning will see it called with `format` after each edit and with `fast` at the end of each turn. Rename that script, or make it follow the contract, before you add or update the harness.

- It is always run from the root of its checkout: the project, or the git worktree inside it (`.claude/worktrees/<name>/`, `.worktrees/<name>/`) where the work happens. A worktree uses its own copy of the script. Another repository nested in the project, such as vendored code or a submodule, is not a checkout: its own script is never run, and the project's is used.
- `format` receives paths relative to that root.
- `fast` and `full` modify no file, except files that git ignores (build output). The harness records the content as it was before the run, so a `fast` that changes files makes the next turn run it again.
- `fast` is meant to finish within five minutes. At the end of a turn it is stopped after 540 seconds, with its child processes. When it ends normally, the processes it leaves in the background, such as a build daemon, keep running.
- The hooks give it no standard input, so it must not ask questions.

When the harness calls it:

- **After each edit by Claude**, `format` runs on the edited file. A failure is reported to Claude; the edit stays.
- **At the end of a turn or of a subagent's run**, `fast` runs in the checkout of the session's working directory, if its content changed since the last run. Files that git ignores and the worktrees inside the project do not count. A failure blocks the end of the turn and gives Claude the end of the output.
- **Before a push**, the [pre-push hook](#the-pre-push-hook) runs `fast`, after its secret scan.

Content that fails is reported once: the turn can then end, and `fast` runs again at the end of a turn only after a file changed. When `fast` reaches the 540 seconds, the turn ends with a warning to you, and that content is not checked again at the end of a turn until it changes. The environment variable `HARNESS_CHECK_FAST_TIMEOUT` sets another limit in seconds; keep it under 600, where Claude Code cancels the hook.

The full output of the last run is in `<git dir>/harness/check-fast.log`, where `<git dir>` is what `git rev-parse --absolute-git-dir` prints; each worktree has its own. When the project is a subdirectory of its repository, the log is in `<git dir>/harness/<subdirectory>/`. Outside a git repository, `fast` runs at the end of every turn but never blocks twice in a row, and the message gives the path of the log.

## The pre-push hook

The setup scripts install `templates/githooks/pre-push` in the project as `.githooks/pre-push`. It is a git hook that belongs to the project: it also applies to pushes made by hand, and needs neither the plugin nor the `.harness` marker.

- It refuses a push that updates or deletes `main` or `master` on the remote: `main` moves there through pull requests. The first push of `main`, which creates the branch on the remote, is allowed.
- On a push that sends a branch, it scans the commits that the remote does not have yet with [gitleaks](https://github.com/gitleaks/gitleaks), and refuses the push when it finds a secret or when the scan fails. A push to a URL or a path, instead of a named remote, scans the whole history of the pushed commits. The message gives the file, the commit and the rule, never the secret. Without gitleaks (`brew install gitleaks`), or in a repository without a working tree, one line says that the scan was skipped.
  - Remove the secret from the commits, and revoke it if it was already pushed elsewhere.
  - Declare a false positive in `.gitleaks.toml`, at the root of the repository. Keep `useDefault = true` under `[extend]` there: without it, the default rules do not run.
  - gitleaks does not see a change made only in a merge of three or more branches or, with a git older than 2.35, in any merge commit. When a merge had a conflict in the file, the path it gives starts with `b/`.
- Then it runs `scripts/check.sh fast` when the repository has that script as an executable file, and refuses the push when it fails. The check sees the files of the working tree, not the pushed commits. The script receives these commits, separated by spaces, in the variable `CHECK_PUSHED_COMMITS`, and may ignore it. The one of the iOS template refuses the push when the checkout is [not exactly the pushed commit](#what-runs-where).
- Last, in an iOS project that sends its analyses to [Sonar](#the-coverage-of-an-ios-project), it runs `scripts/store-coverage.sh`, which stores the coverage that the check measured. When this fails, a line says why and the push goes on.
- `git push --no-verify` bypasses the whole hook once. Claude uses it only when you ask for that bypass explicitly.

Git runs the hook only when `core.hooksPath` is `.githooks`, a setting that is not cloned with the repository. The setup script sets it in the clone where you run it. On every fresh clone, run:

```bash
git config core.hooksPath .githooks
```

That command turns off the hooks the clone already uses: those of another `core.hooksPath`, or active hooks in the repository's `hooks` directory, such as git-lfs. To keep them, call `.githooks/pre-push` from their `pre-push` instead.

In a `.harness` project, the SessionStart hook reminds you when this is missing, and says which other hooks are in use.

The hook does not update itself. To give an existing project its latest version, pull the clone of the harness and run the setup script of the project again.

The setup scripts never replace hooks that the project already uses:

| Situation | What the setup script does |
|---|---|
| The project is the top level of its repository, and `core.hooksPath` is `.githooks`, or is unset with no active hook in the repository's `hooks` directory | installs the hook, sets `core.hooksPath` to `.githooks` |
| `core.hooksPath` has another value, even an empty one, in the repository or in your global git configuration | installs nothing, changes nothing, warns |
| `core.hooksPath` is unset and the `hooks` directory holds a file that does not end in `.sample` | installs nothing, changes nothing, warns |
| The project is a subdirectory of a repository | installs nothing, changes nothing, warns |
| Git cannot read the project's repository | installs nothing, changes nothing, warns |
| The project is not in a git repository | installs the hook, prints the `git config` command to run after `git init` |

Where the hook is installed, a different `.githooks/pre-push` is first copied to `pre-push.bak-<timestamp>`, and the backups are added to the project's `.gitignore`. The warning gives the path of the hook in the harness clone: copy it beside your own hooks and call it from your `pre-push`.

## Add the harness to a project

Follow **one** recipe, the one that matches your project:

| Project | How | Specific to it |
|---|---|---|
| [iOS](#ios) | `templates/ios-setup.sh` does everything | `xcodebuild` and `swift` permissions, Xcode's agent skills |
| [Web](#web) | `templates/web-setup.sh` does everything | npm permissions |
| [Android](#android) | `templates/android-setup.sh` does everything | Gradle permissions, Android plugins |
| [Any project](#any-project) | commands to run by hand | nothing: for Python, Go and everything else |

The recipes assume the harness is cloned in `~/sdlc-harness`. If your clone is elsewhere, adapt the path in the commands, or create a link once: `ln -s /path/to/your/clone ~/sdlc-harness`.

They all lead to the same base: the `.harness` marker, `docs/specs/` and `docs/adr/`, and the harness `CLAUDE.md`. The three scripts also install the [pre-push hook](#the-pre-push-hook).

Then always start Claude Code from the directory that contains `.harness`. Started from a parent directory, Claude Code finds neither the project skills in `.claude/skills/` nor the project settings, and the hooks stay silent.

### The project `CLAUDE.md`

`templates/install-claude-md.sh` installs `templates/project.CLAUDE.md` as the project's `CLAUDE.md`. It describes the workflow below (brainstorming writes the spec, `writing-plans` writes the plan, superpowers does the rest), the document paths and the ADR timing, so that every session in the project follows them.

- **When to run it:** the iOS, Android and web scripts run it for you; in the recipe for any project it is the last command. Run it again after pulling a new version of the harness: nothing detects an outdated copy. The SessionStart hook warns only when `CLAUDE.md` is missing or was not written by the harness.
- **Your existing file:** a `CLAUDE.md` that differs from the template is moved to `CLAUDE.md.bak-<timestamp>` first, and the backups are added to the project's `.gitignore`. The installed file is always the template: move anything you still need from the backup into `docs/steering/`, not back into `CLAUDE.md`. The harness `CLAUDE.md` (not Claude Code itself) tells Claude to load the relevant `docs/steering/` files in every session.
- **Where it runs:** only in a directory that contains `.harness`.

### iOS

This recipe is for a project that already exists. For a new application, [create the project](#create-an-ios-project) instead: it already holds the harness.

```bash
~/sdlc-harness/templates/ios-setup.sh /path/to/project
```

It merges `templates/ios.settings.json` into `.claude/settings.json`, creates `.harness`, `docs/specs/` and `docs/adr/`, and exports Xcode's agent skills with `xcrun agent skills export --output-dir .claude/skills`. Add `--replace-skills` to refresh them after an Xcode update. The export starts Xcode when it is closed and is tried once; if Xcode does not answer, a warning says how to export later (open Xcode, answer what it asks, run the same command again) and the setup goes on. It also installs the pre-push hook and the harness `CLAUDE.md`.

### Android

This recipe is for a project that already exists. For a new application, [create the project](#create-an-android-project) instead: it already holds the harness.

```bash
~/sdlc-harness/templates/android-setup.sh /path/to/project
```

It merges `templates/android.settings.json` into `.claude/settings.json`, creates `.harness`, `docs/specs/` and `docs/adr/`, and installs the pre-push hook and the harness `CLAUDE.md`. Running it again is safe: an existing `CLAUDE.md` or `.claude/settings.json` is backed up before it changes. It runs no Android tool.

The template declares the `android-skills` (`android/skills`) and `android-cli-plugin` (`android/android-cli-plugin`) marketplaces and enables `android-skills@android-skills` and `android-cli@android-cli-plugin`. Claude Code offers to install them when you trust the folder; otherwise run `claude plugin install <plugin>@<marketplace> --scope project`.

### Web

The harness does not impose a stack: `web-setup.sh` works with any framework, or none. Pick the case that matches your project.

**Stack not chosen yet.** Start from an empty directory:

```bash
mkdir my-app && cd my-app
git init -b main
~/sdlc-harness/templates/web-setup.sh .
```

Brainstorming settles the stack, an ADR records the choice, and generating the app becomes the first task of the plan. The directory is no longer empty by then: generate the app in a temporary directory and copy the result in, merging `.gitignore`. Never let a generator remove existing files (`--overwrite` in Vite): that would delete the specs and ADRs.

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

Make this first commit yourself in a terminal: the `protect-main` hook refuses it to Claude. The pre-push hook accepts the first push of `main`; after that, `main` moves on the remote through pull requests.

The script merges `templates/web.settings.json` into `.claude/settings.json`, creates `.harness`, `docs/specs/` and `docs/adr/`, and installs the pre-push hook and the harness `CLAUDE.md`. Running it again is safe. An existing `CLAUDE.md` or `.claude/settings.json` is backed up before it changes, and `harness-sdlc` and superpowers are enabled even if the project had disabled them.

- **Permissions:** `npm test` and the `test`, `build`, `lint` and `typecheck` npm scripts run without a prompt. With pnpm, yarn or bun, add the matching rules to `.claude/settings.json`.
- **Tests:** TDD needs a test runner. If the generator does not install one, add one that fits the stack with the first feature.
- **ADRs:** `require-adr` watches `package.json`, so any uncommitted change to it, even a new script, needs a new or updated ADR. Lock files are not watched.

### Any project

```bash
touch .harness
mkdir -p docs/specs docs/adr
~/sdlc-harness/templates/install-claude-md.sh .       # harness CLAUDE.md
```

This recipe does not install the pre-push hook. In a git repository that has no hooks and no `core.hooksPath`, add it by hand:

```bash
mkdir -p .githooks
cp ~/sdlc-harness/templates/githooks/pre-push .githooks/pre-push
git config core.hooksPath .githooks
```

Whatever the recipe, commit `.harness`, `CLAUDE.md`, `.gitignore`, `docs/`, and `.githooks/` and `.claude/settings.json` when they exist. Do not commit the `*.bak-*` backups.

## Create an Android project

`new-project.sh` creates an Android application with Kotlin and Jetpack Compose. It holds a [check script](#the-check-script), tests, a CI and the harness. The script commits it, creates a private GitHub repository and pushes `main` there.

You need the harness, [installed](#install-on-a-fresh-machine) from a clone of this repository, and:

- `git`, with your name and email address set, and `jq`;
- [Copier](https://copier.readthedocs.io), version 9.12 or later;
- `gh`, signed in with `gh auth login`;
- a JDK 21 or later;
- the Android SDK, installed with Android Studio, with its licenses accepted;
- gitleaks, recommended: without it, the pre-push hook skips its secret scan.

On macOS, Homebrew installs all of them but the SDK:

```bash
brew install git jq copier gh openjdk@21 gitleaks
```

Then, from the clone of the harness:

```bash
cd ~/sdlc-harness
./new-project.sh --platform android --name "My App" --id com.example.myapp --with navigation,hilt,room ~/projects/my-app
```

| Option | Meaning |
|---|---|
| `--platform <platform>` | `android` here. Required |
| `--name <name>` | name of the application. Required |
| `--id <application id>` | application ID, also the package of the code. Required |
| `--with <features>` | features to include, separated by commas: `navigation` (Navigation 3), `hilt`, `room`. None by default |
| `--min-sdk <number>` | minimum SDK, from 24 to 37. 24 by default |
| `--min-ios <version>` | for an iOS project only |
| `--repo <name>` | name of the GitHub repository, `name` or `owner/name`. By default, the name of the directory |
| `--sonar` | sends the analyses of the project to your SonarQube server. [Prepare Sonar once](#prepare-sonar-once) before. Not with `--local` |
| `--local` | creates no GitHub repository. `gh` is not needed. The script does not look for the JDK and the SDK either: you need them when you build |
| `--help` | prints the options |

`--template <source>` and `--template-ref <ref>` are for tests: they take the template from another place or at another git reference.

- The script takes the latest released version of the template from GitHub, not the files of your clone.
- It asks no question. When something is missing, it says what to install and creates nothing.
- The directory must be empty, or not exist yet.
- The push first runs `scripts/check.sh fast`, which takes several minutes. If it fails, the project and its GitHub repository are kept, and the script prints the commands to run next.

The `README.md` of the new project describes its checks and its files for security exceptions.

### Update a project

A project can receive the improvements made to the template since its creation. Commit your work first: Copier refuses to run in a git repository with uncommitted changes. Then, on a new branch of the project:

```bash
copier update --defaults       # --defaults keeps your answers and asks nothing
```

- Only the tooling files change: `scripts/check.sh`, `gradle/quality.gradle.kts`, `config/detekt.yml`, `lint.xml`, `.editorconfig`, `.github/workflows/ci.yml`, `.github/dependabot.yml` and `.copier-answers.yml`. The application code, the library versions and every other file stay as they are.
- In a project that sends its analyses to [Sonar](#settings-of-a-project), `sonar-project.properties` is yours: the update does not change it, but brings it back if you deleted it.
- Your own changes to the tooling files are kept. Where you and the template changed the same lines, Copier leaves conflict markers (`<<<<<<<`), as git does. Solve them before you commit.
- Do not edit `.copier-answers.yml`: Copier records there the version of the template and your answers.
- The files of the harness (`CLAUDE.md`, `.claude/settings.json`, the pre-push hook) do not come from the template. To update them, run `templates/android-setup.sh` again.

## Create an iOS project

With `--platform ios`, the same script creates an application for iPhone and iPad, written in Swift with SwiftUI. It gets the same parts as an Android project, with one difference: [GitHub does not build it](#what-runs-where), your Mac does.

You need the harness, [installed](#install-on-a-fresh-machine) from a clone of this repository, and:

- Xcode 27.2 or later, selected with `xcode-select`;
- an iOS version for the simulator, which `xcodebuild -downloadPlatform iOS` installs;
- `git`, `jq`, Copier and `gh`, as for [Android](#create-an-android-project), and gitleaks, recommended.

`git` comes with Xcode, and `jq` with macOS. Homebrew installs the others:

```bash
brew install copier gh gitleaks
```

Then, from the clone of the harness:

```bash
cd ~/sdlc-harness
./new-project.sh --platform ios --name "My App" --id com.example.myapp --with navigation,swiftdata ~/projects/my-app
```

| Option | Meaning |
|---|---|
| `--platform <platform>` | `ios` here. Required |
| `--name <name>` | name of the application, also of the Xcode project. Required |
| `--id <bundle identifier>` | bundle identifier. Required |
| `--with <features>` | features to include, separated by commas: `navigation` (three tabs), `swiftdata` (a sample store). None by default |
| `--min-ios <version>` | minimum iOS version: `18.x`, `26.x` or `27.x`. 18.0 by default |
| `--repo <name>` | as for Android |
| `--sonar` | sends the analyses of the project to SonarQube Cloud. [Prepare Sonar once](#prepare-sonar-once) before. Not with `--local` |
| `--local` | creates no GitHub repository. `gh` is not needed. The script does not look for Xcode and an iOS version either: you need them when you build |

The script works [as for Android](#create-an-android-project): it takes the latest released version of the template, asks no question, needs a directory that is empty or does not exist yet, and keeps the project when the push fails.

If Xcode is not installed, or does not answer, a warning says that its agent skills were not exported. Run `templates/ios-setup.sh` on the project once Xcode is installed, or open Xcode, answer what it asks, and run the command again.

The `README.md` of the new project describes its checks, its files for security exceptions, and what to do when you add a Swift package.

### What runs where

| Where | When | What |
|---|---|---|
| Your Mac | at the end of a turn that changed files, and before a push | `scripts/check.sh fast`: the lint, the build and the unit tests on a simulator |
| Your Mac | when you run it | `scripts/check.sh full`: the same, then the release build, without signing |
| GitHub, on Linux | for each pull request to `main` and each commit on `main` | `scripts/check.sh lint` and four security tools |

GitHub does not build iOS projects and does not run their tests. An iOS application only builds on macOS, and the CI minutes of private repositories leave no room for that ([ADR 0009](docs/adr/0009-ios-built-on-the-mac-checked-on-linux.md)).

- **Nobody builds** a pull request of Dependabot, a change made on GitHub or a push with `--no-verify`, and a green run on GitHub does not say that they build. Check the branch out on a Mac and run `scripts/check.sh fast` before the merge.
- **On every fresh clone**, run `git config core.hooksPath .githooks`. Without it, nothing is built before a push.
- **A push is refused when the checkout is not exactly the pushed commit**: another commit is checked out, or a file that git does not ignore is changed or new. Xcode compiles every file of a folder, so the check would pass with a file that the push does not send. Commit your work or set it aside, then push again.
- **When the project sends its analyses to Sonar**, the tests on your Mac also measure the coverage, and the push stores it for the CI: see [The coverage of an iOS project](#the-coverage-of-an-ios-project).
- **The tests run on a simulator named `Harness tests`**, with the newest iOS version installed. The script creates it, shares it between projects and leaves it running. It touches no other simulator. One check uses it at a time: a second one waits.
- **The tests are stopped after 300 seconds.** `CHECK_TEST_TIMEOUT` sets another limit in seconds. At the end of a turn, [the limit of the harness](#the-check-script), 540 seconds, covers everything, the wait for the simulator and the build included.

### Update an iOS project

It works [as for Android](#update-a-project), with the same command, on a new branch of the project:

```bash
copier update --defaults
```

- Only the tooling files change: `scripts/check.sh`, `.swift-format`, `.swiftlint.yml`, `.github/workflows/ci.yml`, `.github/dependabot.yml` and `.copier-answers.yml`, and `scripts/store-coverage.sh` in a project that sends its analyses to [Sonar](#sonar). The application code, the Xcode project and every other file stay as they are.
- From a version before v1.1.1, the update turns the Swift entry of `.github/dependabot.yml` into comments, without a conflict. If the project has a Swift package, enable the entry again before you commit: remove `# ` from each line of the block.
- The files of the harness, among them the pre-push hook, do not come from the template. To update them, run `templates/ios-setup.sh` again.

## The shared Android workflow

The projects made from the template have almost no CI code. Their `.github/workflows/ci.yml` calls `.github/workflows/android-ci.yml` of this repository at `@v1`, for each pull request to `main` and each commit on `main`. When `v1` changes, every project gets the change at its next run, without a commit or an update in the project. This also means that the CI of a project runs code that the owner of this repository controls.

In one job on Linux, the workflow runs `scripts/check.sh full`, then four security tools, even when the first part failed:

| Tool | Looks for | Exceptions, in the project |
|---|---|---|
| gitleaks | secrets in the history of the commit | `.gitleaks.toml` |
| mobsfscan | insecure Android code and settings | `.mobsf` |
| Semgrep | insecure code | `.semgrep-exceptions` |
| OSV-Scanner | known vulnerabilities in the dependencies of the release application | `osv-scanner.toml` |

- Any finding fails the run. Fix it, or add an exception with its reason to the file of the tool. The mobsfscan rules that only report a missing hardening measure, such as certificate pinning, are accepted by default.
- The findings are in the summary of the run, which never shows the value of a secret.
- When a run fails, its lint and test reports are kept for 7 days.
- The workflow only reads the repository. It needs no secret: those of [Sonar](#sonar) are optional, and only the step that sends the analysis receives them.
- The Semgrep rules and the list of vulnerabilities are downloaded at each run, so a run can fail without a change in the project.
- On GitHub Free, a failed run does not prevent the merge of a pull request in a private repository. Look at the result before you merge.

## The shared iOS workflow

The `.github/workflows/ci.yml` of an iOS project calls `.github/workflows/ios-quality.yml` of this repository at `@v1`. What is said above of the [Android workflow](#the-shared-android-workflow) applies: when it runs, how a change reaches the projects, the four tools, their files for exceptions. These points differ:

- It runs `scripts/check.sh lint` instead of `full`. The summary of each run says that the application was neither built nor tested.
- mobsfscan and Semgrep use their rules for iOS and for Swift.
- OSV-Scanner reads each `Package.resolved` of the commit. A project without a Swift package passes. The run fails when the project names a remote package that no committed `Package.resolved` holds. A package that OSV-Scanner cannot look up, for example one fetched by SSH, only gets a note in the summary.
- It keeps no report: the findings are in the output and in the summary of the run.

## Sonar

A project made from the template can send its coverage and its quality measures to Sonar. This is optional, and off by default. An Android project goes to your own SonarQube Community server, an iOS project to the Free plan of SonarQube Cloud: the server does not analyse Swift ([ADR 0012](docs/adr/0012-sonar-informs-and-each-platform-has-its-own.md)).

Sonar informs and never blocks. An issue, a red quality gate, a server that is stopped or an expired token changes neither the result of the CI nor that of a push. Nobody makes you look at the results, so open them from time to time.

To start: [prepare Sonar once](#prepare-sonar-once), then [connect each project](#connect-a-project).

### What each platform shows

| | Android | iOS |
|---|---|---|
| Where | your SonarQube server | SonarQube Cloud, which receives the source code |
| After each commit on `main` | an analysis, when the checks of the CI pass | the same |
| For each pull request to `main` | Not analysed: SonarQube Community only knows `main`. A problem shows after the merge | an analysis of what it changes, when the checks of the CI pass: new issues and coverage of the changed lines |
| Who measures the coverage | the CI | your Mac, before a push, which stores it in the GitHub repository under `refs/harness/coverage/` |
| Shown for `main` | line coverage by the unit tests; number of tests, failures and duration; issues, duplication, complexity and size; findings of detekt | the same, without detekt |

### Prepare Sonar once

Everything is stored in the keychain of your Mac. Each command below asks for the value twice and shows nothing. To replace a value, run its command again. Only `new-project.sh` and `connect-sonar.sh` read these values: a Mac that only pushes does not need them.

**For Android projects**, you need a SonarQube Community server that the machines of GitHub can reach on the internet, at an address in `https://` with a certificate that they trust. A server that only answers on your network or through a VPN does not work, nor does a certificate that you signed yourself.

1. Sign in to the server as an administrator. In "My account" > "Security", generate a token of the type "User". It must be a user token of an administrator, because the scripts create projects with it. The CI never receives it. The form also asks for an expiration: choose a date rather than no expiration, because this token opens the whole server. Only the two scripts use it, so the analyses go on after this date, but you have to [replace it](#replace-a-token) before you connect another project.
2. Store the address, for example `https://sonar.example.com`, then the token:

   ```bash
   security add-generic-password -U -a "$USER" -s harness-sonar-server-url -w
   security add-generic-password -U -a "$USER" -s harness-sonar-server-token -w
   ```

3. Check them from the clone of the harness. This shows that your Mac reaches the server, not that GitHub does:

   ```bash
   cd ~/sdlc-harness
   ./connect-sonar.sh --check android
   ```

**For iOS projects**, you need an account on [SonarQube Cloud](https://sonarcloud.io) and an organization on its Free plan, in which this account can create projects. The account must be signed in with GitHub: the tab that step 1 needs only exists then.

1. In "My account" > "Access Tokens" > "Personal Tokens", generate a token. For its expiration, choose "Custom", then a date one year from now, the longest that Cloud accepts. A token without an end date is deleted after 60 days without use.
2. Store the key of your organization, which can differ from its name, then the token:

   ```bash
   security add-generic-password -U -a "$USER" -s harness-sonar-cloud-organization -w
   security add-generic-password -U -a "$USER" -s harness-sonar-cloud-token -w
   ```

3. In the page of your organization, open "Policies" > "Quality profiles" and make "Sonar way comprehensive" the default profile for Swift, in the tab "Language-specific". It has 65 rules, and the profile that Cloud gives by default has 28. The scripts do not do it, because it concerns all the projects of the organization. If Cloud refuses this change, everything else works.
4. Check the two values, from the clone of the harness:

   ```bash
   ./connect-sonar.sh --check ios
   ```

Know these limits of the Free plan:

- **The token opens the whole organization.** Cloud has no token for a single project on this plan, so the GitHub repository of each iOS project holds this one, with your rights. Note its end date: you have to [replace it](#replace-a-token) before.
- **50,000 lines** for all your private projects together. Beyond, Cloud refuses the analysis, and the run only shows a warning.
- **The quality gate cannot be changed.** It asks for 80 % of coverage on the new code, so it can be red while the run on GitHub is green. It blocks nothing.

### Connect a project

**A new project**: add `--sonar` to the command that creates it, for [Android](#create-an-android-project) or [iOS](#create-an-ios-project). The script first checks the values of the keychain, then connects the project before it pushes `main`. For example:

```bash
cd ~/sdlc-harness
./new-project.sh --platform ios --name "My App" --id com.example.myapp --sonar ~/projects/my-app
```

**A project that exists**, made from the template. It needs a repository on GitHub, and you need `gh`, signed in with `gh auth login`, and Copier 9.12 or later (`brew upgrade copier`). Sonar comes with v1.2.0 of the template, which the update below brings. Commit your work first.

If you created the project with `--local`, it has no repository on GitHub yet. Create it from the branch `main` of the project, with the name that you want instead of `my-app`. The push first runs the check of the project, which takes several minutes. If git cannot sign in to GitHub, run `gh auth setup-git`:

```bash
gh repo create my-app --private --source . --remote origin
git push -u origin main
```

Then, in the project:

```bash
git -C ~/sdlc-harness pull
git switch -c choose-sonar
copier update --defaults --data sonar=server      # for iOS: sonar=cloud
~/sdlc-harness/templates/ios-setup.sh .           # for iOS only: the harness, whose pre-push hook stores the coverage
~/sdlc-harness/connect-sonar.sh .
```

`ios-setup.sh` updates all the files of the harness in the project, not only the hook: it also completes `.claude/settings.json`, adds the skills of Xcode and replaces `CLAUDE.md`. If you changed `CLAUDE.md`, your version is kept beside it as `CLAUDE.md.bak-…`, which git ignores: put your changes back in the new one.

Review the result and solve the conflicts if there are any, as for [any update](#update-a-project). Then commit, push the branch and merge its pull request. The first analysis of `main` comes after the merge. The update does not change the `README.md` of the project, so what you read here is not in it.

What `connect-sonar.sh` does, also when `new-project.sh` runs it:

- It creates the project in Sonar, as private, under the key `<owner>_<repository>`. Do not create it by hand.
- It gives `main` as the main branch and the last 30 days as the new code. On the server, it also gives the Kotlin profile "Sonar way comprehensive". A server that does not have this profile, such as version 26.1, keeps its own, and the script says so: choose the profile in Sonar after an update of the server.
- It applies these settings until the first analysis of `main`. After that, they are yours: change them in Sonar, no script will touch them. On SonarQube Cloud, the 30 days are only set when the script creates the project: if the project was already there, choose them in its administration.
- It writes in the GitHub repository the secret `SONAR_TOKEN` and the variable `SONAR_PROJECT_KEY`, with the secret `SONAR_HOST_URL` for Android or the variable `SONAR_ORGANIZATION` for iOS. For Android, the token is a new one that can only analyse this project.
- It never shows the token and the address of the server. You can run it again at any time, for example after an error.

### Read the result of a run

The summary of the run on GitHub, under "Sonar", says what happened:

| The summary says | What to do |
|---|---|
| The analysis was sent, with a link | iOS: open the link |
| The analysis was sent to your SonarQube server | Android: open your server. The summary does not show its address |
| A number of application files have no usable stored coverage | iOS: run `scripts/store-coverage.sh` on your Mac, as said [below](#the-coverage-of-an-ios-project) |
| The stored coverage could not be read, so this analysis has none | iOS: read in the run why the step "Prepare the analysis" failed, then run the workflow again. Your Mac has nothing to do: what it stored is still there |
| The analysis was skipped, because the connection to Sonar is missing | nothing for a pull request of Dependabot, to which GitHub gives no secret. Otherwise, run `connect-sonar.sh` on the project |
| The analysis failed: Sonar refused the token of this project | [replace the token](#replace-a-token) |
| The analysis failed, with another reason | read the reason: a server that does not answer, or an analysis stopped after 10 minutes, for example. Then run the workflow again |

- When a check of the CI fails, no analysis is sent and the summary does not speak of Sonar. The same goes for an Android pull request.
- The CI does not wait for the quality gate: its result is only in Sonar.
- On Android, nothing is sent when a report is missing, because Sonar would show a false progress.

### The coverage of an iOS project

GitHub does not run the tests of an iOS project, so the coverage comes from your Mac ([ADR 0013](docs/adr/0013-ios-coverage-stored-in-git-references.md)). You have nothing to start: the pre-push hook runs the tests, which measure it, then `scripts/store-coverage.sh`, which stores it before the branch is sent. The storage stops after 30 seconds if GitHub does not answer. When it fails, the push goes on.

- **What is stored**: the paths of the Swift files, the numbers of their lines, and the names, results and durations of the tests. No source code, and no name of a person or of a computer.
- **Where**: in the GitHub repository, outside the branches and the tags. GitHub does not show it on its site. To list it: `git ls-remote origin 'refs/harness/coverage/*'`. Each new storage deletes what is more than 90 days old.
- **When it is used**: the CI takes the coverage of a file only if it was measured on the same content of this file. It therefore still serves after a merge.
- **A file that no Mac measured** in its present content, for example after a change made on GitHub or a push with `--no-verify`, is left out of the coverage. The percentage stays true for the other files, and the summary of the run counts those that are missing.
- **A file in which Xcode measured nothing** while the tests ran, because it is in no tested target, counts as 0 %.
- **`git push --dry-run` stores the coverage for real**: git does not tell the hook that the push is a trial.

To measure a commit that no Mac has tested, check it out on your Mac, then run this at the root of the project, and run the workflow again on GitHub:

```bash
scripts/store-coverage.sh      # runs scripts/check.sh fast, then stores the coverage in origin
```

### Settings of a project

The file `sonar-project.properties`, at the root of the project, turns Sonar on and holds its settings. It is yours: `copier update` does not change it. What is useful there:

| Setting | Effect |
|---|---|
| `sonar.sources`, `sonar.tests` | the directories of the code and those of the tests, separated by commas. Add those of a new module or of a local package |
| `sonar.exclusions` | files that Sonar ignores: no issue and no measure |
| `sonar.coverage.exclusions` | files that do not count in the coverage. Sonar still looks for issues there |

The CI ignores the settings that say where the analysis goes, what it is about, how the scanner connects or whether it waits for the quality gate:

- `sonar.host.url`, `sonar.region`, `sonar.organization`, `sonar.projectKey`;
- `sonar.token`, `sonar.login`, `sonar.password`;
- `sonar.projectBaseDir`, `sonar.working.directory`, `sonar.scm.revision`, `sonar.modules`. For several modules, list their directories in `sonar.sources` and `sonar.tests`;
- all those that start with `sonar.scanner.`, `sonar.qualitygate.`, `sonar.branch.` or `sonar.pullrequest.`;
- `http.*` and `https.*`, such as a proxy.

It also gives the paths of the reports itself: of the coverage, the tests, detekt and the libraries. `${…}` is not replaced by a variable, as it would be with the scanner alone: otherwise, a value that refers to the token could publish it.

### Replace a token

**The token of SonarQube Cloud**, before its end date, or when a run says that Sonar refused it:

1. Generate a new one and store it with the same command, for `harness-sonar-cloud-token`: see [Prepare Sonar once](#prepare-sonar-once).
2. Give it to each iOS project, from the clone of the harness:

   ```bash
   ./connect-sonar.sh ~/projects/my-app
   ```

3. When all the projects have the new one, revoke the old one in SonarQube Cloud.

**The token of an Android project**: run `./connect-sonar.sh` on the project. It creates a new token, then revokes the previous one.

**The administrator token of the server**, when it expires, or when `connect-sonar.sh` or `new-project.sh` says that your server refuses it: generate a new one and store it, for `harness-sonar-server-token`: see [Prepare Sonar once](#prepare-sonar-once). Then revoke the old one on the server, in "My account" > "Security". The projects do not use it, so there is nothing else to do.

**The address of the server** has changed: store the new one, then run `./connect-sonar.sh` on each Android project.

### Turn Sonar off

Do not only delete `sonar-project.properties`: the next update would bring it back. Commit your work, then, on a new branch of the project:

```bash
copier update --defaults --data sonar=none
```

This removes the settings, the script that stores the coverage and the lines of Sonar in `ci.yml`. Commit, push and merge. Then, if you do not plan to come back, delete what remains on GitHub. In the project:

```bash
gh secret delete SONAR_TOKEN
gh variable delete SONAR_PROJECT_KEY
gh secret delete SONAR_HOST_URL              # Android
gh variable delete SONAR_ORGANIZATION        # iOS
```

For iOS, the stored coverages also remain, and nothing deletes them any more, even after 90 days. They hold the names of your files and of your tests. To delete them, in the project:

```bash
git ls-remote origin 'refs/harness/coverage/*' | cut -f 2 | grep '^refs/harness/coverage/' | xargs -r git push origin --delete
```

- Delete the project in Sonar by hand, in its administration.
- For Android, also revoke the token of the project on the server. Its name starts with `harness-<owner>_<repository>-`.

## Daily workflow

After setup, start Claude Code from the directory that contains `.harness` and describe the feature you want. Superpowers `brainstorming` starts and writes `docs/specs/<feature>/design.md`. The harness chains three phases: specification and design with brainstorming (with UI design in the middle for features that have screens), architecture decisions at the end of brainstorming, then execution with superpowers. Each step leaves a deliverable in the repository. The first code edit of a project needs at least one EARS criterion somewhere in `docs/specs/`, so a new project starts with a feature spec, not with tooling.

Documents never go under `docs/superpowers/`: the harness overrides superpowers' default locations, so that document paths do not depend on the tool that wrote them. Specs and plans live in `docs/specs/<feature>/`, ADRs in `docs/adr/`. `<feature>` is a short kebab-case slug chosen when the folder is created; it never changes afterwards, because test names carry it.

### 1. Specification and design (brainstorming)

| Step | Tool | Deliverables |
|---|---|---|
| Requirements (EARS) | `brainstorming`, with the `harness-sdlc:ears-spec` skill | the `## Requirements` section of `docs/specs/<feature>/design.md`, approved first |
| UI design (features with a user interface) | a design tool such as Claude Design, once the requirements are approved | screens, or a link to them, in `docs/specs/<feature>/ui/`, referenced from `design.md` |
| Design | `brainstorming` | the rest of `docs/specs/<feature>/design.md`: intent, goals, approaches, design |

- You approve the requirements section, then the design, then the plan, one at a time.
- `design.md` holds the requirements as `### Requirement <N>: <title>` blocks, each with an `#### Acceptance Criteria` list of numbered EARS criteria. The `lint-ears` hook rejects a `design.md` whose criteria are not EARS.
- UI design sits between requirements and design: the acceptance criteria are the checklist of states to draw (empty, loading, error, disabled), and `design.md` then describes views that match agreed screens. When `design.md` already exists, check it against the screens before `writing-plans`. The visual language shared by all features (colours, type, spacing, components) is recorded once in `docs/steering/`. This step is an instruction in the global rules, the project `CLAUDE.md` and the SessionStart context; no hook enforces it.
- When `docs/steering/` exists, the harness `CLAUDE.md` makes Claude load the files that are relevant to the task.
- Requirement IDs are derived from the numbering: `### Requirement 2`, criterion `3.` of the `login` spec is `REQ-login-2.3`. Tests carry the full ID in their name. Never renumber a requirement or a criterion once a test cites it; a removed criterion stays, struck through and followed by `(removed)` or `(removed <reason>)`.
- Work that is not a user-facing feature (tooling, a refactoring) follows the same paths, `docs/specs/<topic>/design.md` and `plan.md`; its design may have no Requirements section.

### 2. Architecture decisions

| When | Tool | Deliverables |
|---|---|---|
| At the end of brainstorming, once `design.md` is approved and before `writing-plans` | `harness-sdlc:adr` skill | `docs/adr/NNNN-title.md`, one per choice made between real alternatives, `Proposed` until you accept it, linked to or from `design.md` |
| Whenever a build manifest changes | same skill, enforced by the `require-adr` hook | a new or updated ADR |

At the end of brainstorming, write the ADRs before ending the turn and before `writing-plans`. Choices local to the feature stay in `design.md` only. The first row is an instruction given by the project `CLAUDE.md` and the SessionStart hook, not a blocking hook; the SessionStart hook also warns when design documents exist and `docs/adr/` is empty.

### 3. Execution (superpowers)

| Step | Skill | Deliverables |
|---|---|---|
| Implementation plan | `writing-plans`, fed by `design.md` | `docs/specs/<feature>/plan.md` |
| Implementation | `test-driven-development` inside `subagent-driven-development`: an implementer subagent and a reviewer subagent per task, committing on a feature branch | tests (at least one per requirement ID, written before the code), the code |
| Bug or failing test | `systematic-debugging` | the root cause, a test that reproduces it, the fix |
| Review | `requesting-code-review` (fresh reviewer subagents, including one for the whole branch), `receiving-code-review` | an independent reviewer's report and the fixes |
| Verification | `verification-before-completion` | the test and build output that proves the result |
| Wrap-up | `finishing-a-development-branch` | a pull request, or the merged branch, when you ask for it |

- Four hooks guard this phase: no code edit while superpowers is not enabled, none until `docs/specs/` holds a valid EARS criterion, none from the main session, and no commit on `main` or `master`. In a project with a [check script](#the-check-script), two more format each edited file and run `scripts/check.sh fast` at the end of each turn.
- The main session plans and dispatches; it does not write code. It still edits docs, specs and ADRs. In a `.harness` project, commits on a feature branch are allowed without asking (subagents commit each task); never commit on `main` or `master`; push and merge only when you ask.
- Specs, plans and ADRs written by the main session are committed on a feature branch (or a `docs/<topic>` branch), not on `main`. `main` moves on the remote through pull requests, opened and merged only when you ask. A local merge into `main` that you ask for and that conflicts is finished with `git merge --continue` (a plain `git commit` on `main` is refused); squash merges are not used.

## Moving to a claude.ai marketplace later

The plugin lives in `plugins/harness-sdlc/`, not at the repo root, so the repository stays a plain multi-plugin marketplace that claude.ai can sync.

1. Add the repository as a personal marketplace on claude.ai, and register it locally with `claude plugin marketplace add --claudeai <name>`. It is then known as `claudeai-<name>`.
2. Replace `harness-sdlc@harness` with `harness-sdlc@claudeai-<name>` under `enabledPlugins`, and remove the `harness` marketplace, in `dotfiles/settings.json` and `templates/*.settings.json`.
3. `claude plugin marketplace remove harness`, re-run `dotfiles/install.sh`, then `claude plugin install harness-sdlc@claudeai-<name>`.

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

Plain bash, no framework. Some tests need Copier or gitleaks: without them they are skipped, and fail in CI. Each case runs against a temporary project directory whose name contains a space. `workflow-docs.test.sh` checks that the README, the global rules and the project template describe the same workflow steps. `layering.test.sh` checks that the plugin and the dotfiles do not depend on the tooling of one kind of project.

The tests in `tests/android/` generate Android projects, build them and plant defects in them. They need Copier, a JDK 21, the Android SDK, Python 3.10 to 3.14 and the network, and take several minutes each. Run one at a time:

```bash
tests/android/combination.sh navigation-hilt-room    # or base, or other features in this order
tests/android/defects.sh
```

They stop the Gradle daemons at the end, also those of your other projects that use the same Gradle version.

The scripts in `tests/ios/` do the same for iOS. All but `generate.sh` need a Mac:

| Script | Does | Needs |
|---|---|---|
| `tests/ios/generate.sh <combination> <directory>` | generates a project with the harness and commits it. It builds nothing | Copier, `jq` |
| `tests/ios/combination.sh <combination>` | generates a project, runs its `scripts/check.sh full` and checks the requirements of the template | the same, Xcode 27.2 or later, an iOS version for the simulator, the network |
| `tests/ios/defects.sh` | plants one defect at a time in the project with the two features, and checks that the right tool refuses it | the same, and the tools of `ci/install-security-tools.sh` on the `PATH` |
| `tests/ios/install-ios.sh` | installs the iOS version of the selected Xcode for the simulator | `jq`, Xcode, the network |

A combination is `base`, `navigation`, `swiftdata` or `navigation-swiftdata`. `generate.sh` and `combination.sh` also take a minimum iOS version, after the other arguments. For example:

```bash
tests/ios/combination.sh navigation-swiftdata
tools="$(mktemp -d)"                       # the installer needs Python 3.10 to 3.14
ci/install-security-tools.sh "$tools" && PATH="$tools/bin:$PATH" tests/ios/defects.sh
```

- With `SONAR=server` for Android or `SONAR=cloud` for iOS in front of the command, `combination.sh` generates a project that has chosen [Sonar](#sonar), and also checks its coverage. It contacts no Sonar.
- `combination.sh` and `defects.sh` leave the simulator `Harness tests` running, as the check script does.
- `install-ios.sh` is for the CI. **It downloads several gigabytes** when the iOS version of the selected Xcode is missing, and does nothing when it is there.

On GitHub, `.github/workflows/ci.yml` runs the quick tests on each pull request to `main`. It also builds the generated projects of a platform when the pull request changes its template, the setup of the harness (`templates/`), its shared workflow or the CI. `tests/changed.sh` decides which platforms are concerned: a file that both use, such as `copier.yml`, counts for both. Its last job, `Result`, sums up all the others. On a push to `main` with such a change, it runs only the jobs that save a cache of the downloaded files, which the next pull requests restore, and for iOS, which has no cache, the archive and the shared workflow.

The iOS projects are built there on macOS runners, which are free for a public repository. The CI of the projects themselves uses none.

### Raise the version of a security tool

`ci/install-security-tools.sh` installs exact versions, and refuses a file whose SHA-256 sum is not the expected one. Nothing updates them by itself, and Dependabot does not watch them.

**gitleaks, OSV-Scanner**: change the version and the two sums at the top of the script. The sums are on the release page of the tool. Copy the same values to `tests/android-security.test.sh`.

**Semgrep, mobsfscan**: `ci/semgrep-requirements.txt` and `ci/mobsfscan-requirements.txt` hold the tool and every Python package that it needs. They are the only place for these versions. Never edit them by hand: write them again with [uv](https://docs.astral.sh/uv/), from the root of the repository. For example, for Semgrep:

```bash
echo "semgrep==1.190.0" | uv pip compile --universal --python-version 3.10 --generate-hashes \
  --only-binary :all: --no-annotate --no-strip-extras --output-file ci/semgrep-requirements.txt -
```

- For mobsfscan, replace the name and the version, and the name in the output file. It brings its own version of Semgrep.
- The command keeps the version of the other packages when it can. Add `--upgrade` to take the latest ones, for example after a security fix.
- One file serves Linux x64 and macOS arm64, with Python 3.10 to 3.14. Python 3.15 waits for a wheel of `ruamel.yaml.clib`, which mobsfscan brings. To accept another version of Python, check that every package has a wheel for it, then change `find_python` in the script.
- Set the new version of the tool in `tests/android-security.test.sh`, which refuses a difference. That test only checks the form of the files.
- Check that every package has a wheel for Linux x64, which is what CI installs, for both files. `tests/android/defects.sh` run on a Mac covers macOS only. The command downloads the wheels, which it throws away:

  ```bash
  for tool in semgrep mobsfscan; do
    wheels="$(mktemp -d)"
    pip download --quiet --dest "$wheels" --only-binary :all: --require-hashes \
      --platform manylinux_2_34_x86_64 --platform manylinux_2_28_x86_64 --platform manylinux_2_17_x86_64 \
      --python-version 3.12 --requirement "ci/$tool-requirements.txt" && echo "$tool: ok" || echo "$tool: no wheel"
    rm -rf "$wheels"
  done
  ```

  A package that fails with "from versions: none" or a list of other versions has no Linux wheel for this version. A wheel for another `manylinux` level than these three, which a new version may need, makes it fail too: add the level it names.
- Then run `tests/android/defects.sh`, which installs the tools and plants defects for them, and [`tests/ios/defects.sh`](#tests), for which you install them first.

A change in `ci/` reaches the projects when `v1` moves: see [Release](#release).

### Raise the version of SwiftLint

The check script of the iOS projects, `project/ios/scripts/check.sh`, downloads one exact version of SwiftLint, and refuses a file whose SHA-256 sum is not the expected one. Nothing updates it by itself.

1. In this script, change `SWIFTLINT_VERSION` and the two sums of `install_swiftlint`: `portable_swiftlint.zip` for macOS, `swiftlint_linux_amd64.zip` for Linux. The sums are on the release page of SwiftLint.
2. Replace the old version and the old sums everywhere in `tests/check-script-ios.test.sh`, then run it. It uses a fake SwiftLint.
3. Run `tests/ios/combination.sh navigation-swiftdata` and `tests/ios/defects.sh`, which use the real one. On a Mac they try the file for macOS only: the job `iOS shared workflow` of the pull request tries the one for Linux.

The projects get the new version with `copier update`, after a new tag: see [Release](#release). It can bring new rules, which their code then has to follow.

### Raise the version of the Sonar scanner

`ci/install-sonar-scanner.sh` installs one exact version of the scanner, and refuses a file whose SHA-256 sum is not the expected one. Nothing updates it by itself.

1. In this script, change `SONAR_SCANNER` and the two sums: `linux-x64` for GitHub, `macosx-aarch64` for a Mac. Sonar publishes each sum next to its archive, at the same address followed by `.sha256`.
2. Replace the old version and the old sums in `tests/sonar-analysis.test.sh`, then run it. It downloads nothing.
3. Try the real one on your Mac. The job `Tests` of the pull request tries the one for Linux:

   ```bash
   scanner="$(mktemp -d)"
   ci/install-sonar-scanner.sh "$scanner" && "$scanner/bin/sonar-scanner" --version
   ```

The projects get it when `v1` moves: see [Release](#release). Look then at the summary of a run of each platform: only a real Sonar shows that an analysis still works, and a failure leaves the run green.

### Raise the version of Xcode in the CI

The macOS jobs of this repository use the Xcode that `DEVELOPER_DIR` names, in one place: the top of `.github/workflows/ci.yml`. The image of these jobs, `xcode-27`, must hold this version.

1. Change it there, and the value that `tests/workflows.test.sh` expects, then run this test.
2. With this Xcode selected on your Mac, run `tests/ios/combination.sh` for each combination, then `tests/ios/defects.sh`. The pull request also runs them on GitHub, where `tests/ios/install-ios.sh` first installs the iOS version of this Xcode if the image does not have it.

The minimum version of the projects, Xcode 27.2, is another value: it is in `project/ios/scripts/check.sh` and `project/ios/README.md.jinja`.

### Shipping a change

This section is about the plugin and the files used from the clone. For the template and the shared workflows, see [Release](#release).

Installed plugins are cached by version: a change to `plugins/harness-sdlc/` reaches the projects only when `version` changes.

1. Bump `version` in `plugins/harness-sdlc/.claude-plugin/plugin.json`. Without it, no machine gets the change.
2. Get the change on `main` on GitHub: the marketplace reads the default branch.
3. On each machine already [moved to the GitHub marketplace](#move-an-existing-machine-to-the-github-marketplace), then restart Claude Code:

   ```bash
   claude plugin marketplace update harness
   claude plugin update harness-sdlc@harness    # again from each project where the plugin is installed at project scope
   ```

The other files come from the clone: after a `git pull`, `dotfiles/CLAUDE.md` applies to the next session, `dotfiles/settings.json` needs `dotfiles/install.sh` again, and a change in `templates/` needs the setup script again in each project.

To try work in progress before a release, load the plugin from the clone for one session. From the root of the clone:

```bash
claude --plugin-dir plugins/harness-sdlc
```

From another project, give the full path of that directory.

### Release

The template and the shared workflows are released separately, each for the two platforms at once, from a commit of `main` whose pull request passed the CI:

| What | Released by | Who gets it |
|---|---|---|
| Template (`copier.yml`, `project/android/`, `project/ios/`) | a new tag `vX.Y.Z` on `main` | new projects, and the others when they run `copier update` |
| Shared workflows (`android-ci.yml`, `ios-quality.yml`, `ci/`) | moving the branch `v1` to `main` | every project, at its next CI run |

Get the merged commit first:

```bash
git switch main && git pull
```

To release the template, with the next version number:

```bash
git tag vX.Y.Z
git push origin vX.Y.Z
```

To release the workflows:

```bash
git push origin main:v1
```

- **Create no other tag in this repository**, for the plugin or for anything else. Copier reads the tags as versions of the template and takes the latest one.
- Moving `v1` acts on all the projects at once. A change that existing projects could not follow goes to a new branch `v2` instead.
- When a template version needs a change of a workflow, release the workflows first. This was the case of `v1.1.0`, the first version that offers iOS: its projects call `ios-quality.yml`, which `v1` had to hold. It is also the case of `v1.2.0`, whose projects can give their connection to Sonar to the workflow: GitHub refuses a workflow call that names an input or a secret that `v1` does not know.
- `new-project.sh` and the CI of the projects need a first release: a tag `vX.Y.Z` and the branch `v1`.

Every project runs the code of `v1`, so protect both branches in the settings of the repository on GitHub:

- **Protect `main`**: require a pull request and the check `Result`. Require no other check: the jobs that build are skipped when there is nothing to build, and a skipped job does not always have the name it has when it runs.
- **Protect `v1`**: refuse force pushes and deletion, but do not require a pull request there. Otherwise GitHub refuses `git push origin main:v1`.
