# 0013. The coverage of iOS is stored in git references of the project

- Status: Accepted
- Date: 2027-01-01
- Deciders: repository owner
- Related: docs/specs/sonar/design.md (REQ-sonar-5.1 to 5.7), ADR 0009

## Context and problem statement

iOS applications are only tested on the Mac (ADR 0009), and the CI on Linux sends the analysis to Sonar. How
does the coverage get from one to the other?

## Decision drivers

- Nothing to start by hand, and no access to Sonar from the Mac.
- No macOS runner.
- The coverage of a file must never be applied to another version of this file.

## Considered options

1. The pre-push hook stores it in the GitHub repository, under `refs/harness/coverage/`.
2. The Mac runs the scanner itself.
3. The coverage is committed with the code.
4. A macOS runner tests again.

## Decision outcome

Chosen option: **git references outside the branches and the tags.** Tried on the private pilot on 2027-01-01:
GitHub accepts them in one second, shows no branch or tag, and starts no workflow. The report names
the git blob of each file, and the CI uses it only for a file with the same blob.

### Consequences

- Good: it also works after a merge, because the files keep their blob.
- Good: no new service and no new secret. The job reads the references with its read access.
- Good: 3 kB for 12 files.
- Bad: these references are invisible in the interface of GitHub. The hook deletes those of more than 90
  days.
- Bad: a commit that no Mac has tested, such as one of Dependabot, has no coverage for the files it
  changes. They are left out of the measure and counted in the summary.
- Bad: GitHub does not document that such references start no workflow.

## Pros and cons of the other options

- Scanner on the Mac: direct, but a token on each Mac, a longer push, and a new run after each merge.
- Committed report: it would change at each commit and conflict at each merge.
- macOS runner: it would use up the 2,000 minutes a month.
