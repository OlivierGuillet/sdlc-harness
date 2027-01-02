# 0014. Both platforms use the command-line scanner of Sonar

- Status: Accepted
- Date: 2027-01-01
- Deciders: repository owner
- Related: docs/specs/sonar/design.md (REQ-sonar-4.1, 4.5, 7.1, 7.3), ADR 0006

## Context and problem statement

Sonar offers a Gradle plugin for Android and a command-line scanner for every language. Which one sends the
analysis?

## Decision drivers

- The token must only reach the step that sends the analysis.
- iOS has no Gradle.
- The Kotlin rules that need types must work.

## Considered options

1. The command-line scanner for both platforms.
2. The Gradle plugin for Android, the command line for iOS.

## Decision outcome

Chosen option: **the command-line scanner, 8.5.0, for both.** Tried on 2027-01-01 with SonarQube Community Build
26.12 and with SonarQube Cloud, where it analysed Swift on Linux without a build.

### Consequences

- Good: one script, and no plugin that has to follow the versions of Gradle and of the Android plugin.
- Good: the token never enters a build, which runs the code of the project and of its plugins.
- Bad: the list of the libraries has to be given to the scanner. Without it, the rules that need types find
  nothing and say nothing. Without this list, the harness sends no analysis.
- Bad: the version and the checksum of the scanner are to be raised by hand.

## Pros and cons of the other options

- Gradle plugin: it finds the sources, the reports and the libraries by itself, but runs in the build with
  the token.
