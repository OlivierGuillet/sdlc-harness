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
    if [ -f "$d/design.md" ]; then
      n="$(spec_criteria "$d/design.md" | wc -l | tr -d ' ')"
    fi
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
if [ -d "$ROOT/docs/specs" ]; then
  [ -n "$(find "$ROOT/docs/specs" -mindepth 2 -maxdepth 2 -name design.md -print -quit)" ] && decision_docs=1
fi
[ "$decision_docs" -eq 1 ] && [ "$adrs" = "none yet" ] && warnings="${warnings}
- Design documents exist but docs/adr/ has no ADR records: once the design is approved, read the docs/specs/*/design.md files, then propose one ADR per choice made between real alternatives (adr skill)."
grep -qF -- '<!-- harness-sdlc:project-claude-md -->' "$ROOT/CLAUDE.md" 2>/dev/null || warnings="${warnings}
- CLAUDE.md is missing or was not written by the harness: tell the user to run \`templates/install-claude-md.sh\` from their sdlc-harness clone on this project."
if [ -f "$ROOT/.githooks/pre-push" ] && hooks_dir="$(git -C "$ROOT" rev-parse --git-path hooks 2>/dev/null)"; then
  case "$hooks_dir" in /*) ;; *) hooks_dir="$ROOT/$hooks_dir" ;; esac # where git looks for hooks
  in_use="" # the hooks that core.hooksPath=.githooks would turn off
  if hooks_path="$(git -C "$ROOT" config --get core.hooksPath 2>/dev/null)"; then
    in_use="core.hooksPath is '$hooks_path'"
  else
    hooks_path=""
    for f in "$hooks_dir"/*; do
      case "$f" in *.sample) continue ;; esac
      [ ! -f "$f" ] || in_use="hooks in $hooks_dir"
    done
  fi
  if [ "$hooks_path" = ".githooks" ] || [ "$(real_dir "$hooks_dir" || true)" = "$(real_dir "$ROOT/.githooks")" ]; then
    : # active
  elif [ -n "$in_use" ]; then
    warnings="${warnings}
- .githooks/pre-push is not active in this clone, which uses other hooks ($in_use). Tell the user that \`git config core.hooksPath .githooks\` activates it but turns those hooks off; to keep them, call .githooks/pre-push from their pre-push hook instead."
  else
    warnings="${warnings}
- .githooks/pre-push is not active in this clone: tell the user to run \`git config core.hooksPath .githooks\`."
  fi
fi

quality=""
if check_script "$ROOT"; then
  quality="
Quality: this project has scripts/check.sh. Edited files are formatted automatically, and \`scripts/check.sh fast\` (lint and unit tests) runs at the end of each turn and blocks it when it fails. Run \`scripts/check.sh fast\` yourself instead of calling the tools one by one."
fi

ctx="This project uses the SDLC harness (.harness marker present). Guardrail hooks are active.
Workflow:
1. Specs with superpowers brainstorming: it writes docs/specs/<feature>/design.md. Its \`## Requirements\` section comes first, in EARS (ears-spec skill), with IDs REQ-<feature>-<N>.<M>, and is approved before the rest of the design. Never write documents under docs/superpowers/.
2. UI design, for a feature with a user interface: after the requirements section is approved, the screens are designed and kept (or linked) in docs/specs/<feature>/ui/, then referenced from design.md.
3. Architecture or dependency change: write an ADR in docs/adr/ (adr skill). Also at the end of brainstorming: one ADR per choice made between real alternatives, before writing-plans and before ending the turn.
4. Planning: writing-plans writes docs/specs/<feature>/plan.md.
5. Execution with superpowers: test-driven-development (one failing test per REQ ID first), subagent-driven-development (implementer and reviewer subagents; the main session does not write code), requesting-code-review, verification-before-completion.
Blocking rules: no code edit without superpowers enabled and an EARS spec in docs/specs; code edits from the main session are refused; commits on main or master are refused; malformed EARS criteria are rejected; a turn cannot end with manifest changes and no ADR.${quality}
Current specs: ${specs}
Current ADRs: ${adrs}${warnings:+
Warnings:${warnings}}"

jq -n --arg c "$ctx" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}}'
