# Quality hooks, Android setup and GitHub marketplace

Status: requirements and design approved on 2026-12-28. Implemented on
2026-12-29 (harness 0.6.0) and merged in pull request 1 on 2026-12-29.

This is step 1 of four. Steps 2 to 4 (Copier template for Android, then iOS,
then Sonar, MobSF and DAST) each get their own design and plan.

## Intent

The harness enforces specs, ADRs and branches, but nothing about the quality of
the code itself. iOS and Android projects are about to get a common entry
point, `scripts/check.sh`. This step makes the harness run it at the right
moments, in any project that provides it, and prepares the repository to be
consumed from GitHub instead of from a local clone.

The harness stays usable in projects that are neither iOS nor Android: nothing
in this step depends on a mobile platform, and a project without
`scripts/check.sh` behaves exactly as it does today.

## Terms

- **Checkout**: the project root, or a git worktree inside it
  (`.claude/worktrees/<name>/`, `.worktrees/<name>/`).
- **Check script**: an executable file `scripts/check.sh` at the root of a
  checkout. The project owns it. Its contract:

  | Call | Does | Exit status |
  |---|---|---|
  | `scripts/check.sh format [file…]` | reformats the given files in place, ignoring those it does not handle; without a file, the whole checkout | 0, or non-zero when a file cannot be formatted |
  | `scripts/check.sh fast` | lint and unit tests | 0 when everything passes |
  | `scripts/check.sh full` | everything; CI only, the harness never calls it | 0 when everything passes |

  It is always run from the root of its checkout.
- **Setup scripts**: `templates/ios-setup.sh`, `templates/android-setup.sh` and
  `templates/web-setup.sh`.

## Requirements

### Requirement 1: Android setup script

#### Acceptance Criteria

1. When `templates/android-setup.sh` is run on a project directory, the script shall merge `templates/android.settings.json` into the project's `.claude/settings.json`, keeping the keys and permissions already there.
2. When `templates/android-setup.sh` is run on a project directory, the script shall create `.harness`, `docs/specs/` and `docs/adr/` and install the harness `CLAUDE.md`.
3. If the merge changes an existing `.claude/settings.json`, then the script shall first copy it to `settings.json.bak-<timestamp>` and add the backup pattern to the project's `.gitignore`.
4. If an unknown option is given, then the script shall exit with status 1, print `error: unknown option: <option>` and leave the project directory unchanged.
5. When `templates/android-setup.sh` is run a second time on the same project, the script shall change the content of no file and create no backup.

### Requirement 2: Format hook

#### Acceptance Criteria

1. When Claude writes or edits a file in a checkout of a `.harness` project that has a check script, the format hook shall run `scripts/check.sh format <file>` from the root of that checkout.
2. When the edited file lies in a git worktree inside the project, the format hook shall use the check script and the root of that worktree.
3. When `scripts/check.sh format` exits with status 0, the format hook shall exit with status 0 and print nothing.
4. If `scripts/check.sh format` exits with a non-zero status, then the format hook shall exit with status 2 and write the end of the script's output, at most 8,000 characters, to standard error.
5. If the project has no `.harness` marker, the checkout has no check script, or the edited file is outside the project or no longer exists, then the format hook shall exit with status 0, print nothing and run no command.

### Requirement 3: Fast check at the end of a turn

#### Acceptance Criteria

1. When a turn of the main session or the run of a subagent ends in a checkout of a `.harness` project that has a check script, and the content of the checkout differs from the content last checked, the fast-check hook shall run `scripts/check.sh fast` from the root of that checkout.
2. If `scripts/check.sh fast` exits with a non-zero status, then the fast-check hook shall block the end of the turn with a message that holds the end of the script's output, at most 8,000 characters, and the path of the full log.
3. When `scripts/check.sh fast` exits with status 0, the fast-check hook shall let the turn end and print nothing.
4. While the content of the checkout is identical to the content last checked, the fast-check hook shall let the turn end without running the check script, whether the last check passed or failed.
5. The fast-check hook shall keep its record of the last checked content and its log inside the git directory of the checkout, so that neither appears in `git status`.
6. When the working directory of the session lies in a git worktree inside the project, the fast-check hook shall check that worktree.
7. If the checkout is not in a git repository, then the fast-check hook shall run `scripts/check.sh fast` at the end of each turn and shall not block the same turn twice in a row.
8. If the project has no `.harness` marker or the checkout has no check script, then the fast-check hook shall exit with status 0, print nothing and run no command.
9. If `scripts/check.sh fast` runs longer than 540 seconds, then the fast-check hook shall stop it, record the content as checked, let the turn end and warn the user that the check did not finish.

### Requirement 4: Pre-push hook

#### Acceptance Criteria

1. When a push would update or delete `main` or `master` on the remote, the pre-push hook shall refuse the push and print the branch name and the `git push --no-verify` bypass.
2. When a push creates `main` or `master` on a remote that does not have it yet, the pre-push hook shall not refuse the push for that reason.
3. When a push updates or creates at least one branch in a repository that has a check script, the pre-push hook shall run `scripts/check.sh fast` and refuse the push if it exits with a non-zero status.
4. When a push targets other branches in a repository without a check script, the pre-push hook shall allow the push and run no command.
5. When a setup script is run on a git repository whose `core.hooksPath` is unset or equal to `.githooks`, the script shall install `.githooks/pre-push` and set `core.hooksPath` to `.githooks`.
6. If `core.hooksPath` is set to another directory, then the setup script shall leave that setting and that directory untouched and print a warning that names the hook to call from the existing hooks.
7. If `.githooks/pre-push` exists with a different content, then the setup script shall first copy it to `pre-push.bak-<timestamp>` and add the backup pattern to the project's `.gitignore`.
8. If the project is not a git repository, then the setup script shall install `.githooks/pre-push` and print the command `git config core.hooksPath .githooks` to run after `git init`.
9. When a session starts in a `.harness` project that has `.githooks/pre-push` while `core.hooksPath` is not `.githooks`, the session-start hook shall add a warning that gives the command `git config core.hooksPath .githooks`.
10. If `core.hooksPath` is unset and the `hooks` directory of the repository holds a hook other than the `.sample` files, then the setup script shall leave the git configuration and that directory untouched, install no file and print a warning that names the hook to call from the existing hooks.

### Requirement 5: GitHub marketplace source

#### Acceptance Criteria

1. The global settings template `dotfiles/settings.json` shall declare the `harness` marketplace with a `github` source and shall hold no machine-specific path.
2. When `dotfiles/install.sh` is run on a machine whose settings declare the `harness` marketplace with a `directory` source, the installer shall replace that source with the `github` source, leaving no `path` key in it, and keep every other key of the user's settings.
3. The project settings templates `templates/ios.settings.json`, `templates/android.settings.json` and `templates/web.settings.json` shall declare the `harness` marketplace with the same `github` source.
4. When `dotfiles/install.sh` finishes, the installer shall print the commands that move an existing installation from the `directory` marketplace to the `github` one.

### Requirement 6: Independence from the mobile tooling

#### Acceptance Criteria

1. The plugin in `plugins/` and the global rules and settings in `dotfiles/` shall hold no reference to Copier or to the template directories `project/ios` and `project/android`.

## Goals

- A project that provides `scripts/check.sh` gets its code formatted after
  every edit and checked at the end of every turn and before every push, with
  no hook of its own to write.
- An Android project is set up with one command, like an iOS or a web one.
- The plugin reaches every machine and every project from GitHub, at a version
  chosen by a release, not from the state of a working tree.
- Everything above is covered by the bash tests of this repository.

## Non-goals

- No `scripts/check.sh` is written or installed in this step. The Android one
  needs Gradle plugins that only the Copier template configures (step 2); the
  iOS one comes with step 3. Until then the new hooks stay idle in existing
  projects.
- No Copier template, no CI workflow, no `new-project.sh`.
- No setup script for "any project": that recipe stays manual.
- No automatic update of the plugin. Updating stays an explicit command.
- No CI for this repository yet. Step 2 creates `.github/workflows/`.
- No removal of the need for a clone: `dotfiles/install.sh` and the setup
  scripts are still run from one.

## Anti-goals

- A harness project without a check script behaving differently from 0.5.0.
- A turn that can never end because a check keeps failing.
- A plugin hook that runs anything in a project without the `.harness` marker.
- A setup script that overwrites a git hook, changes a `core.hooksPath` the
  project already uses, or silently turns off hooks that live in `.git/hooks/`
  (git-lfs, a hook manager).
- A change in this repository reaching the projects before it is released.

## Constraints

- Hook and setup scripts run with the bash 3.2 that macOS ships, and need only
  `git` and `jq`. Without `jq` a hook exits silently, as today.
- Installers are idempotent and never overwrite a file without a backup
  (`CLAUDE.md` of this repository).
- The repository is public: no token, no private URL, no machine-specific path
  in a versioned file.
- Today the plugin is read live from the main checkout of this clone by every
  project on this machine. The work is therefore done in a git worktree; the
  main checkout stays on `main` until the merge.

## Facts established by the study (2026-12-28)

From the Claude Code documentation (hooks reference, plugin pages) and from
Claude Code 2.1.352 on this machine:

- `PreToolUse` and `PostToolUse` hooks of a plugin also fire for the tool calls
  of subagents. `agent_id` is present in the input only inside a subagent.
- `PostToolUse` cannot undo an edit. With exit status 2 its standard error is
  shown to Claude. A formatter run on `Write|Edit` is a documented pattern.
- `Stop` fires when the main agent finishes; a subagent fires `SubagentStop`.
  Both are blocked by `{"decision": "block", "reason": …}` on standard output,
  or by exit status 2. With exit status 2, an output that contains "No such
  file" is taken for a missing script and does not block: the JSON form avoids
  that trap, and `require-adr.sh` already uses it.
- After eight consecutive blocks by `Stop` hooks, Claude Code ends the turn
  anyway. The count restarts each time Claude calls a tool.
- A command hook is cancelled after 600 seconds by default. A hook that times
  out renders no decision, so it does not block. No maximum is documented.
- The input field `cwd` is the worktree root once Claude has entered a
  worktree. `CLAUDE_PROJECT_DIR` is the directory the session started in.
- Output passed back to Claude is capped at 10,000 characters.
- With a `github` marketplace source, `version` in `plugin.json` pins the
  plugin: users stay on the cached copy until the string changes. Without
  `version`, they follow every commit. Auto-update is off by default for
  marketplaces other than Anthropic's.
- "A declared marketplace whose source changed in settings: Claude Code
  re-fetches it from the new source." This is not what was measured, see below.
  Removing a marketplace uninstalls its plugins.
- `claude plugin update <plugin>` acts on the most specific scope where the
  plugin is installed for the current project. On this machine the plugin is
  installed once at user scope and at project scope in two projects.
- `claude --plugin-dir <path>` loads a plugin from a directory for one session.
- A hook may print `{"systemMessage": …}` to show a warning to the user.

Measured on this machine, in a throwaway session: a `PostToolUse` hook rewrote
a file after `Write`, and the `Edit` that followed, with no `Read` in between,
applied without error. A formatter in the hook does not cost Claude a re-read.

Not documented, measured on 2026-12-29 in a throwaway configuration directory,
for a machine whose `harness` marketplace is a folder:

- The settings change alone does not move it. After `install.sh`,
  `claude plugin marketplace update harness` and
  `claude plugin update harness-sdlc@harness` still read the folder.
- `claude plugin marketplace add OlivierGuillet/sdlc-harness` repoints it to
  GitHub and keeps its plugins installed. `claude plugin update
  harness-sdlc@harness` then installs the version on the default branch there,
  even when it is older than the installed one.
- The same `marketplace add` succeeds on a new machine, where the settings
  already declare the marketplace.

From this repository:

- `dotfiles/install.sh` deep-merges the template over the user's settings. A
  `directory` source merged with a `github` one keeps the stale `path` key.
- `tests/workflow-docs.test.sh` asserts the plugin version (`0.5.0`) and that
  the README, the global rules and the project template describe the same
  workflow.
- This repository already delivers its own git hook through a versioned
  `.githooks/` directory and `core.hooksPath`.

## Approaches

### One repository or two

This choice covers the four steps; it is recorded here because step 1 is the
first to depend on it.

1. **Chosen: one public repository** for the harness (plugin, dotfiles, setup
   scripts), the Copier template and the reusable CI workflows. The template
   generates the call to the workflows, and the workflows call the check script
   the template provides: a change to that contract is one commit, tested
   together. Project settings have one source. The owner is the only user.
   Three things are versioned separately so that they do not collide: the
   plugin by `version` in `plugin.json`, the template by full `vX.Y.Z` tags
   (Copier reads every tag of the repository as a template version), the
   workflows by a `v1` branch. Public, so that CI here does not use the
   2,000 minutes of the private projects and the marketplace and workflows need
   no credentials.
2. Two repositories: harness on one side, template and workflows on the
   other. Two clones and a compatibility to track between them, for no gain
   while both halves have the same visibility and the same user. It becomes
   the right choice if one half must be private or is used by someone else.
3. Three repositories, with the workflows apart from the template. Rejected:
   it separates the two parts that change together.

The base must stay usable outside iOS and Android. Dependencies therefore go
one way: plugin and dotfiles know nothing of the template (Requirement 6).

### Where the quality hooks live

1. **Chosen: in the plugin.** The hooks call the project's check script when
   it exists. One implementation, tested here; any kind of project opts in by
   adding the script; a fix reaches every project with a plugin update.
2. In each project's `.claude/settings.json`. The project is self-contained,
   but the hooks are duplicated per platform, a fix needs an update of every
   project, and projects outside the mobile template get nothing.

### When the fast check runs again

1. **Chosen: when the content of the checkout changed since the last check.**
   A turn that changed nothing costs nothing, a fix is checked again, and a
   failure that Claude cannot fix is reported once instead of looping.
2. At every end of turn. Simple, but each question asked in a project costs a
   lint and a test run, and a failing check blocks eight times in a row.
3. Only when `stop_hook_active` is false, as `require-adr.sh` does. No loop,
   but the fix made after a failure is never checked.

### How the plugin is distributed

1. **Chosen: GitHub source, version pinned in `plugin.json`.** Projects get a
   change only after a release. No absolute path, and a machine needs no clone
   to load the plugin.
2. GitHub source without a version. Every pushed commit is live, including a
   broken one.
3. Keep the `directory` source. Every project runs whatever the working tree
   of the clone contains, and each machine needs the clone at a known path.

### How the pre-push hook is delivered

1. **Chosen: a versioned `.githooks/pre-push` and `core.hooksPath`.** The hook
   travels with the repository and is self-contained; this repository already
   works that way. Each clone needs one `git config`, which the session-start
   hook reminds of.
2. A copy in `.git/hooks/`. Not versioned, lost on every clone.
3. A hook manager (lefthook, pre-commit, husky). One more tool and runtime to
   install in native projects, for a single hook.

## Design

### Check script contract

The table under Terms is the contract. Two additions:

- `fast` and `full` do not modify files of the checkout that git does not
  ignore. The fast-check hook relies on it: it records the content it checked
  before the run.
- `format` receives paths relative to the root of the checkout.
- `fast` is meant to finish within five minutes. The hook stops it after 540
  seconds, before Claude Code cancels the hook itself at 600.

The README gets a section that states the contract, so that a web or Python
project can write its own script.

### Plugin (version 0.6.0)

`hooks/scripts/lib.sh` gains three helpers:

- `checkout_root <path>`: the git top level that contains the path when it lies
  inside the project and shares the git common directory of the project root,
  that is when it is a worktree of the project's own repository. Otherwise the
  project root: a repository nested in the project (vendored code, a submodule)
  is not a checkout, and its `scripts/check.sh` is never run. The project root
  is also used when it is not in a git repository. It replaces nothing in the
  existing path classification.
- `check_script <checkout>`: succeeds when `<checkout>/scripts/check.sh` is a
  regular executable file.
- `harness_state_dir <dir>`: where the hooks keep their files,
  `<git dir>/harness/`, or `<git dir>/harness/<path>/` for a project in the
  subdirectory `<path>` of its repository.

`hooks/scripts/format-file.sh`, `PostToolUse` on `Write|Edit|MultiEdit`,
timeout 120 seconds:

1. Marker gate (`lib.sh`). Read `tool_input.file_path`; stop silently when it
   is empty, outside the project or not an existing regular file.
2. Resolve the checkout of the file; stop silently without a check script.
3. From the checkout root, run `scripts/check.sh format <relative path>`,
   capturing standard output and error together.
4. Status 0: exit 0, no output. Otherwise: the last 8,000 characters of the
   output on standard error, after a first line that names the command and its
   status, and exit 2.

`hooks/scripts/check-fast.sh`, on `Stop` and on `SubagentStop`, timeout 600
seconds:

1. Marker gate. Resolve the checkout from the input `cwd`; stop silently
   without a check script.
2. In a git repository, compute the fingerprint of the checkout: one hash of
   the content of the work tree, that is every tracked or untracked file that
   git does not ignore. Ignored files (build output) do not count, and a
   commit that changes no file does not change the fingerprint. The worktrees
   inside the project (`.claude/worktrees/`, `.worktrees/`) are checkouts of
   their own and do not count either. Computing it leaves the index
   and the object database of the repository as they were: git works on a copy
   of the index and puts the objects it creates in a temporary directory
   (`GIT_OBJECT_DIRECTORY`, with the repository's own objects as an alternate),
   both removed right after. The content of an
   untracked file, a large one or a `.env` that git does not ignore, therefore
   never stays in the object database. When the fingerprint cannot be computed,
   the hook behaves as outside a git repository.
3. If the fingerprint equals the recorded one, exit 0.
4. Run `scripts/check.sh fast` from the checkout root, writing its whole output
   to the log file. Then record the fingerprint computed in step 2.
5. Status 0: exit 0, no output. Otherwise print
   `{"decision": "block", "reason": …}` and exit 0. The reason names the
   command and its status, holds the last 8,000 characters of the log, gives
   the path of the log, and asks to fix the failures (in the main session, by
   dispatching a subagent for code changes, since `require-subagent.sh` refuses
   them there) or to tell the user why they cannot be fixed now.

Record and log are `harness/check-fast.state` and `harness/check-fast.log`
under the git directory of the checkout (`git rev-parse --absolute-git-dir`),
so each worktree has its own. For a project in a subdirectory of its
repository they are in `harness/<path>/`, so projects that share a repository
do not share them.

Outside a git repository there is no fingerprint: the hook runs the check at
every end of turn, and exits 0 without running it when `stop_hook_active` is
true.

Time limit. Without it, a check that outlasts the hook timeout would be
cancelled with nothing recorded, and every later end of turn would wait ten
minutes again. The hook therefore runs the check under its own limit, 540
seconds, read from the environment variable `HARNESS_CHECK_FAST_TIMEOUT` when
it is set (the tests use a few seconds). When the limit is reached the hook
stops the check and its child processes, records the fingerprint, and prints
`{"systemMessage": …}` naming the limit and the log. It does not block: Claude
cannot fix a slow check, and the pre-push hook and CI still run it in full.

ADR guard beside the fast check. `stop_hook_active` is true whichever `Stop`
hook blocked, so a failed fast check would switch `require-adr.sh` off for the
rest of the turn. When it blocks, `require-adr.sh` now records the changed
manifests in `require-adr.state`, in the state directory of the project. When
`stop_hook_active` is true, it lets the turn end only if that record equals the
current list; when it is false, it evaluates as before. It removes the record
when it has nothing to block. Alone, it still blocks once per turn, unless
the list of manifests changes after its block. If the record
cannot be written, it never blocks while `stop_hook_active` is true, as before.

`hooks/hooks.json` gets the three entries. `session-start.sh` adds the warning
of criterion 4.9. When the clone already uses other hooks (another
`core.hooksPath`, or active hooks in the repository's `hooks` directory), the
warning says which ones, that the command would turn them off, and that they
can call `.githooks/pre-push` instead. A `core.hooksPath` that resolves to the
project's `.githooks` directory gives no warning. When the project
root has a check script, it also adds one line telling Claude that
`scripts/check.sh fast` is the way to run lint and tests.

Two runs of the fast check may overlap when parallel subagents share one
checkout. This is accepted: both report on the content they saw.

### Pre-push hook

`templates/githooks/pre-push` is the single source. It is a bash script with no
dependency on the harness, since it also runs on machines that do not have it.
It is a file of the project, not a guardrail of the plugin: it protects a
repository that has no branch protection, for pushes made by hand as well, so
it does not look at the `.harness` marker.

`main` then moves on the remote through pull requests merged on GitHub. The
rules in `dotfiles/CLAUDE.md` and `templates/project.CLAUDE.md` say so, and
add: Claude never passes `--no-verify` to `git push` unless the owner asks for
that bypass in so many words; when a push of `main` is refused, it reports the
refusal and proposes a pull request. No plugin hook enforces this: `protect-main.sh` is
left as it is.

For each line git gives it (`<local ref> <local sha> <remote ref> <remote sha>`):

- remote ref `refs/heads/main` or `refs/heads/master` with a remote sha that is
  not all zeros: refuse. This covers updates and deletions; a creation has an
  all-zero remote sha and passes.
- a remote ref under `refs/heads/` with a local sha that is not all zeros
  marks the push as carrying a branch.

If nothing was refused, the push carries a branch and the repository top level
has a check script, it runs `scripts/check.sh fast` there and refuses the push
when it fails. The check sees the working tree, not the pushed commits; this
is accepted, CI checks the commits. The variables git sets for its hooks
(`GIT_DIR` and the others of `git rev-parse --local-env-vars`) are removed
from the environment of the check, so that a test suite that creates its own
repositories does not act on the project's. Every refusal names
`git push --no-verify`.

`templates/lib.sh` gains `install_pre_push <project>`, called by the three
setup scripts after the marker step:

| Situation | Action |
|---|---|
| The project is the top level of a git repository, `core.hooksPath` is `.githooks`, or is unset with no active hook in the repository's `hooks` directory | install the file, set `core.hooksPath` to `.githooks` |
| `core.hooksPath` set to another directory | install no file, change nothing, warn |
| `core.hooksPath` unset, and the `hooks` directory (`git rev-parse --git-path hooks`) holds a file that does not end in `.sample` | install no file, change nothing, warn |
| The project is a subdirectory of a git repository | install no file, change nothing, warn |
| Not a git repository | install the file, print the `git config` command |
| `.githooks/pre-push` identical to the source | report "up to date" |
| `.githooks/pre-push` different | back it up with `backup_path`, ignore `.githooks/pre-push.bak-*`, then install |

In the three "warn" rows the warning gives the path of
`templates/githooks/pre-push` in the harness clone, as the script to copy
beside the project's own hooks and to call from its `pre-push`. Since no
`.githooks/pre-push` is installed there, the session-start warning of
criterion 4.9 does not fire in those projects.

The installed file is executable. The closing message of each setup script
lists `.githooks/` among the paths to commit.

### Android setup script

`templates/android-setup.sh` follows `templates/web-setup.sh` line for line,
with `templates/android.settings.json`: options, `jq` check, settings merge,
marker and docs folders, pre-push hook, harness `CLAUDE.md`. It runs no Android
tool and installs no plugin: Claude Code offers the two Android plugins when
the folder is trusted, as the README already says.

### Marketplace and settings

- `dotfiles/settings.json`: `extraKnownMarketplaces.harness.source` becomes
  `{"source": "github", "repo": "OlivierGuillet/sdlc-harness"}`, with no `ref`.
  The marketplace keeps its name, so every `harness-sdlc@harness` key stays
  valid.
- `dotfiles/install.sh`: the `${HARNESS_ROOT}` substitution goes. After the
  deep merge, the `source` of the `harness` marketplace is replaced as a whole
  by the template's; the other keys of that entry (`autoUpdate`) are kept. The generated file stays, since it still carries
  the merge with personal keys. The closing message gives the migration
  commands below.
- The three project settings templates declare the same marketplace, and allow
  `Bash(scripts/check.sh:*)` and `Bash(./scripts/check.sh:*)`.
  `merge_settings` replaces the `source` of that marketplace as a whole too.
- `plugin.json`: version `0.6.0`. `.claude-plugin/marketplace.json` is
  unchanged: the relative plugin source is supported in a GitHub marketplace.

### Documents

- README: layout, fresh-machine install from GitHub, the hook table (two new
  rows), a section on the check script, the Android recipe (now a script), the
  pre-push hook, and "Shipping a change" rewritten for releases. The section
  "Moving to a claude.ai marketplace later" keeps only what is still ahead.
- `dotfiles/CLAUDE.md` and `templates/project.CLAUDE.md`: the two new
  guardrails, and the rule that a project's check script is the entry point
  for lint and tests.
- `tests/workflow-docs.test.sh` keeps passing; its version assertion becomes
  `0.6.0`.

## Tests

Bash, in `tests/`, in the style of the existing files. Each criterion has at
least one case whose function name starts with its ID, for example
`REQ_quality_hooks_3_4_skips_unchanged_content`. They are written before the
code they cover.

| File | Criteria | How |
|---|---|---|
| `android-setup.test.sh` | 1.1 to 1.5 | as `web-setup.test.sh` |
| `format-file.test.sh` | 2.1 to 2.5 | hook fed with JSON; a fake check script that logs its arguments and working directory |
| `check-fast.test.sh` | 3.1 to 3.9 | same, in real git repositories and worktrees; 3.9 with `HARNESS_CHECK_FAST_TIMEOUT` set to a few seconds |
| `pre-push.test.sh` | 4.1 to 4.4 | real `git push` to a local bare repository |
| `git-hooks-setup.test.sh` | 4.5 to 4.8, 4.10 | the three setup scripts |
| `require-adr.test.sh` | 3.2 | the ADR guard alone, and beside a fast check that blocks |
| `session-start.test.sh` | 4.9 | added cases |
| `marketplace.test.sh` | 5.1 to 5.4 | `install.sh` run from a copy of `dotfiles/` with `CLAUDE_CONFIG_DIR` in a temporary directory, so that neither this clone nor `~/.claude` is touched |
| `layering.test.sh` | 6.1 | `git grep` over `plugins/` and `dotfiles/` |

## Checks

Before the merge:

1. Every test file passes, old and new.
2. `claude plugin validate . --strict` and
   `claude plugin validate plugins/harness-sdlc --strict` pass.
3. By hand, in a throwaway `.harness` project with a fake check script, loaded
   with `claude --plugin-dir`: an edit is reformatted; a failing `fast` blocks
   the end of the turn once and shows the output; a subagent that leaves a
   failure is blocked. This is done as soon as the two hooks exist, not at the
   end, since a surprise here changes the hooks.
4. An independent reviewer reads the diff (rule of this repository for
   installer and hook changes).

## Rollout

The order matters: once a machine reads the plugin from GitHub, it gets what
is on the default branch there, not what is in the clone.

1. Merge to `main` and push, when the owner asks. Before that, step 2 would be
   a downgrade.
2. On this machine: `dotfiles/install.sh`, then `claude plugin marketplace add
   OlivierGuillet/sdlc-harness`, which repoints the folder marketplace and keeps
   the plugins, then `claude plugin update harness-sdlc@harness`.
3. Run `claude plugin update harness-sdlc@harness` again from each project where
   the plugin is installed at project scope, then restart Claude Code.
   `claude plugin marketplace list` must show the GitHub source and
   `claude plugin list` version 0.6.0 read from the plugin cache.
4. On a new machine: `dotfiles/install.sh`, the same `marketplace add`, then
   `claude plugin install harness-sdlc@harness` and
   `claude plugin install superpowers@claude-plugins-official`.
5. Optional, per existing project: run its setup script again to get the
   pre-push hook and the marketplace declaration.

A project that already has an executable `scripts/check.sh` with another
meaning will see it called with `format` after each edit and with `fast` at the
end of each turn. Rename that script, or make it follow the contract, before
you add or update the harness.

From then on a change ships with a version bump, a push,
`claude plugin marketplace update harness` and
`claude plugin update harness-sdlc@harness`. Work in progress is tried with `claude --plugin-dir
plugins/harness-sdlc`.

## Going back

Before the merge nothing has changed for the projects. After it,
`claude plugin marketplace add <path of the clone>` puts this machine back on
the clone. The new hooks do nothing in a project
without a check script, and the pre-push hook is removed per project by
deleting `.githooks/pre-push`.

## Architecture decisions

Accepted by the owner on 2026-12-28:

- [ADR 0001](../../adr/0001-one-public-repository-three-version-lines.md): one
  public repository for the harness, the project template and the CI
  workflows, with three separate version lines.
- [ADR 0002](../../adr/0002-quality-hooks-in-the-plugin-call-a-project-check-script.md):
  quality hooks live in the plugin and call a check script owned by the
  project.
- [ADR 0003](../../adr/0003-plugin-distributed-from-github-with-a-pinned-version.md):
  the plugin is distributed from a GitHub marketplace with a pinned version.

## Left to the builder

- How the fingerprint is computed, as long as it has the properties above.
- The wording of messages and warnings.
- Whether the three setup scripts share more code than `lib.sh` holds today.
- How the changes are split into tasks and commits.
