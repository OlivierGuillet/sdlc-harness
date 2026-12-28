---
name: ears-spec
description: EARS requirements for the harness. Use when writing, reviewing or fixing the requirements of a feature in docs/specs/<feature>/design.md (or a legacy requirements.md), when the harness lint-ears hook reports a malformed acceptance criterion, or when turning acceptance criteria into tests (requirement ID to test mapping).
when_to_use: '"write requirements", "EARS", "acceptance criteria", "lint-ears failed", "which tests cover this requirement", before writing the first failing test of a feature.'
---

# EARS requirements

Requirements are written during superpowers `brainstorming`, in the `## Requirements`
section of `docs/specs/<feature>/design.md`. This skill adds three rules the
harness enforces so that every requirement is mechanically checkable and
transposable into tests.

The structure the hooks and the coverage check read:

```markdown
## Requirements

### Requirement 1: <title>

#### Acceptance Criteria

1. When <trigger>, the <system> shall <response>.
2. The <system> shall <response>.
```

A project set up earlier may keep a legacy `docs/specs/<feature>/requirements.md`
with the same structure. When a feature folder has one, its criteria come from
that file only; otherwise from `design.md`.

## Rule 1: every acceptance criterion is a valid EARS sentence

Each numbered item under a `#### Acceptance Criteria` heading must match one of
the five EARS patterns. Keywords stay in English, case does not matter.

| Pattern | Template |
|---|---|
| Ubiquitous | `The <system> shall <response>` |
| Event-driven | `When <trigger>, the <system> shall <response>` |
| State-driven | `While <state>, the <system> shall <response>` |
| Unwanted behaviour | `If <condition>, then the <system> shall <response>` |
| Optional feature | `Where <feature is included>, the <system> shall <response>` |

Combinations are allowed (`While <state>, when <trigger>, the <system> shall …`).
One criterion = one observable behaviour. Avoid vague words (fast, user-friendly,
appropriate, etc.); give a measurable threshold instead.

The `lint-ears` hook rejects any criterion that does not start with
`When|While|If|Where|The` and contain `shall`. Fix the sentence; do not
silence the lint by moving the text out of the Acceptance Criteria list.

## Rule 2: every criterion has a stable ID

IDs are derived from the requirement and criterion numbers, so nothing extra
has to be written in the spec:

```
REQ-<feature>-<requirement number>.<criterion number>
```

`docs/specs/login/design.md`, `### Requirement 2`, criterion `3.` gives
`REQ-login-2.3`.

Never renumber existing requirements or criteria once tests reference them:
append new ones at the end and mark removed ones `~~struck through~~ (removed)`:
the whole sentence struck through, followed by `(removed)`, which the lint requires.
`(removed)` may carry a reason, with a date if useful:
`~~<old sentence>~~ (removed 2026-12-24: <reason>)`.

If a spec line must carry an explicit ID (spec written without numbered requirements), use
`- [REQ-<feature>-<n>.<m>] <EARS sentence>`; the lint checks those lines too.

## Rule 3: every ID is covered by at least one test

Before implementation (superpowers `test-driven-development`), write at least
one failing test per criterion, carrying the ID in its name or annotation:

- Swift Testing: `@Test("REQ-login-2.3 locks account after 5 failed attempts")`
- XCTest: `func test_REQ_login_2_3_locksAccountAfterFiveFailures()`
- JUnit/Kotlin: `@DisplayName("REQ-login-2.3 …")` or `` fun `REQ-login-2_3 locks account`() ``
- Jest/Vitest: `it("REQ-login-2.3 locks account after 5 failed attempts", …)`

Translate the EARS structure directly into Given/When/Then:

| EARS part | Test part |
|---|---|
| `While <state>` / `Where <feature>` | Given (arrange) |
| `When <trigger>` / `If <condition>` | When (act) |
| `the <system> shall <response>` | Then (assert) |

Unwanted-behaviour (`If`) criteria always need a negative-path test.

## Coverage check

To list criteria without a test, compute the IDs from the spec (`requirements.md`
if the folder has one, else `design.md`) and grep the test sources:

```bash
f=login; d="docs/specs/$f"; [ -f "$d/requirements.md" ] && s="$d/requirements.md" || s="$d/design.md"
awk -v f="$f" '
  function run(s, c,   n) { n = 0; while (substr(s, n + 1, 1) == c) n++; return n }
  function opens(s,   c, n) { sub(/^[ \t]+/, "", s); c = substr(s, 1, 1)
    if (c != "`" && c != "~") return 0
    n = run(s, c); if (n < 3) return 0
    if (c == "`" && index(substr(s, n + 1), "`")) return 0
    FC = c; return n }
  function closes(s, c, n,   m) { sub(/^[ \t]+/, "", s); m = run(s, c)
    return m >= n && substr(s, m + 1) ~ /^[[:space:]]*$/ }
  { L[NR] = $0 }
  END { for (i = 1; i <= NR; i++) {
    if (n = opens(L[i])) { c = FC; for (j = i + 1; j <= NR && !closes(L[j], c, n); j++) ; if (j <= NR) { i = j; continue } }
    l = L[i]
    if (l ~ /^### Requirement [0-9]+/) { match(l, /[0-9]+/); r = substr(l, RSTART, RLENGTH) }
    if (l ~ /^#### Acceptance Criteria/) { a = 1; continue }
    if (l ~ /^#/) a = 0
    if (a && l ~ /^[0-9]+\./) { split(l, p, "."); print "REQ-" f "-" r "." p[1] }
  } }' "$s" \
  | while read id; do grep -rqF -e "$id" -e "${id//[.-]/_}" Tests tests src 2>/dev/null || echo "uncovered: $id"; done
```

Report uncovered IDs during superpowers `verification-before-completion`.
