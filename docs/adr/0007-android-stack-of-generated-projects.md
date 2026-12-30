# 0007. Stack of the generated Android projects

- Status: Accepted
- Date: 2026-12-29
- Deciders: repository owner
- Related: docs/specs/android-template/design.md (REQ-android-template-1.1, 1.5 and 2.1 to 2.7)

## Context and problem statement

The template replaces `android-generator-plugin`. It has to fix a set of versions that work
together, the libraries it offers, and the way their code is tested.

## Decision drivers

- The eight combinations of features must build and pass strict lint.
- Tests run at the end of each turn and in CI, without an emulator.
- Current stable versions, except where they are incompatible.

## Considered options

- Kotlin: 2.5.0, or 2.4.21.
- Navigation: Navigation 3, or the generator's `NavigationSuiteScaffold` alone.
- Tests of the interface and of the database: Robolectric on the JVM, or a managed device.

## Decision outcome

- **Kotlin 2.4.21** with AGP 9.5.3, Gradle 9.9.4 and KSP 2.3.16. Hilt 2.61 refuses the metadata
  of Kotlin 2.5.0. Dependabot ignores 2.5 until Hilt supports it.
- **SDK**: `minSdk` 24 by default, `targetSdk` 37, `compileSdk` 37.2, which Compose 2026.12.00
  requires. JDK 21, which Robolectric requires for SDK 37.
- **Navigation 3**, **Hilt** and **Room 2.8**, each optional. The generator's navigation option did
  not depend on Navigation 3 and showed the same screen three times.
- **Robolectric** for every test, in `src/test`. No instrumented test.

### Consequences

- Good: the whole test suite of a new project runs in seconds and costs no emulator minutes.
- Bad: nothing runs on a real Android runtime. A crash that R8 causes in the release build is not
  seen before step 4 or a manual test.
- Bad: Kotlin is one minor version behind, by hand, until Hilt catches up.
- Bad: the SDK platform 37.2 is downloaded on the first build of each machine.

## Pros and cons of the other options

- Kotlin 2.5.0 with a forced metadata library: possible, but it runs Hilt with a library it was not
  tested with.
- Managed device: closer to a phone, too slow for the end of a turn and expensive in CI.

## More information

- 2026-12-30: kotlinx.serialization, used with navigation only, goes from 1.9.0 to 1.13.0, the current
  stable version. It is built with Kotlin 2.4.10, so Gradle keeps the standard library of Kotlin 2.4.21,
  and no other dependency changes. A version built with Kotlin 2.5 would raise that library: wait for Hilt.
