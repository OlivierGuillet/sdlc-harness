#!/usr/bin/env bash
# SessionStart (signal only): inject the harness workflow and the current state
# of specs and ADRs as additional context.
. "$(dirname "$0")/lib.sh"

specs="none yet"
if [ -d "$ROOT/docs/specs" ]; then
  list=""
  for d in "$ROOT"/docs/specs/*/; do
    [ -d "$d" ] || continue
    f="$(basename "$d")"
    n=0
    [ -f "$d/requirements.md" ] && n="$(spec_criteria "$d/requirements.md" | wc -l | tr -d ' ')"
    list="${list}${list:+, }${f} (${n} criteria)"
  done
  [ -n "$list" ] && specs="$list"
fi

adrs="none yet"
if [ -d "$ROOT/docs/adr" ]; then
  count="$(find "$ROOT/docs/adr" -maxdepth 1 -name '[0-9][0-9][0-9][0-9]-*.md' | wc -l | tr -d ' ')"
  last="$(find "$ROOT/docs/adr" -maxdepth 1 -name '[0-9][0-9][0-9][0-9]-*.md' -exec basename {} .md \; | sort | tail -3 | paste -sd ',' - | sed 's/,/, /g')"
  [ "$count" -gt 0 ] && adrs="${count} (latest: ${last})"
fi

warnings=""
decision_docs=0
[ -f "$ROOT/docs/steering/roadmap.md" ] && decision_docs=1
if [ "$decision_docs" -eq 0 ] && [ -d "$ROOT/docs/specs" ]; then
  [ -n "$(find "$ROOT/docs/specs" -mindepth 2 -maxdepth 2 \( -name brief.md -o -name design.md \) -print -quit)" ] && decision_docs=1
fi
[ "$decision_docs" -eq 1 ] && [ "$adrs" = "none yet" ] && warnings="${warnings}
- Discovery or design documents exist but docs/adr/ has no ADR records: read docs/steering/roadmap.md and the brief.md and design.md files under docs/specs/, then propose one ADR per choice made between real alternatives (adr skill)."
[ -d "$ROOT/.claude/skills/kiro-spec-init" ] || warnings="${warnings}
- cc-sdd skills are not installed in this project: run \`npx cc-sdd@latest --claude-skills --kiro-dir docs\`."
grep -qF -- '<!-- harness-sdlc:project-claude-md -->' "$ROOT/CLAUDE.md" 2>/dev/null || warnings="${warnings}
- CLAUDE.md is missing or was not written by the harness (cc-sdd may have rewritten it): tell the user to run \`templates/install-claude-md.sh\` from their sdlc-harness clone on this project. Until then, the harness workflow above overrides what CLAUDE.md says about /kiro-impl and implementation."

ctx="This project uses the SDLC harness (.harness marker present). Guardrail hooks are active.
Workflow:
1. Specs with cc-sdd: /kiro-steering, /kiro-discovery, /kiro-spec-init, /kiro-spec-requirements, design, tasks, /kiro-validate-*. Specs live in docs/specs/<feature>/. Do NOT use /kiro-impl or /kiro-spec-batch.
2. Acceptance criteria must be EARS (ears-spec skill); IDs are REQ-<feature>-<N>.<M>.
   UI design, for a feature with a user interface: after its requirements are approved and before /kiro-spec-design, the screens are designed and kept (or linked) in docs/specs/<feature>/ui/, then referenced from design.md.
3. Architecture or dependency change: write an ADR in docs/adr/ (adr skill). Also after /kiro-discovery and after each /kiro-spec-design: one ADR per choice made between real alternatives, before ending the turn. cc-sdd never writes ADRs itself.
4. Execution with superpowers: writing-plans (fed by docs/specs/<feature>/tasks.md), test-driven-development (one failing test per REQ ID first), subagent-driven-development (implementer and reviewer subagents; the main session does not write code), requesting-code-review, verification-before-completion.
   Use brainstorming only for work not covered by a cc-sdd spec (tooling, refactoring, a small change, a design question the spec leaves open). A feature with approved requirements.md and design.md goes straight from tasks.md to writing-plans.
Blocking rules: no code edit without superpowers enabled and an EARS spec in docs/specs; code edits from the main session are refused; commits on main or master are refused; malformed EARS criteria are rejected; a turn cannot end with manifest changes and no ADR.
Current specs: ${specs}
Current ADRs: ${adrs}${warnings:+
Warnings:${warnings}}"

jq -n --arg c "$ctx" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}}'
