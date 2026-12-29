# 0006. Quality tools are configured in one applied Gradle script, detekt from its command line

- Status: Accepted
- Date: 2026-12-29
- Deciders: repository owner
- Related: docs/specs/android-template/design.md (REQ-android-template-3.5 to 3.9 and 4.5), ADR 0004

## Context and problem statement

Generated projects use Spotless with ktlint, Android Lint in strict mode and detekt 2, still an
alpha. Their configuration has to be updated by the template (ADR 0004) without touching the
build files of the project, and an alpha must not be able to break the build.

## Decision drivers

- A template update must be able to change a tool or its version alone.
- detekt must not depend on the Kotlin and Android plugins that Dependabot updates.
- detekt should run with type information: 52 of its 129 default rules need it.

## Considered options

1. One script, `gradle/quality.gradle.kts`, applied by the root build file, with its own plugin
   versions; detekt started from its command line with the classpath of the application.
2. Plugins declared in the root build file and the version catalog, detekt included.
3. A convention plugin in an included build.

## Decision outcome

Chosen option: **one applied script, and the detekt command line in full analysis mode**. Tried on
2026-12-29 with detekt 2.0.0-alpha.8, AGP 9.5.3 and Kotlin 2.4.21.

### Consequences

- Good: one tooling file holds the whole configuration; the version catalog holds none of it.
- Good: a failure of detekt is a failed process, which `check.sh` turns into a warning.
- Bad: the script reaches the Android extension without its types, because an applied script does
  not see the classes of the Android plugin. A renamed property fails at run time.
- Bad: the configuration that holds detekt must stay non consumable, or Gradle hands it to the
  unit tests in place of the application.
- To reconsider when detekt 2.0 is stable: its Gradle plugin would replace the task.

## Pros and cons of the other options

- Root build file and catalog: the usual way, but both belong to the project, and detekt's plugin
  must match the versions of Kotlin and AGP.
- Convention plugin: typed and recommended for large builds, but compiled on every cold CI run.
