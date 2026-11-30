#!/usr/bin/env bash
# PreToolUse (blocking): refuse code edits from the main session. Claude Code
# adds agent_id to the hook input only inside a subagent, so its absence means
# the main session is editing.
. "$(dirname "$0")/lib.sh"

rel="$(target_rel_path)"
[ -n "$rel" ] && is_code_file "$rel" || exit 0

[ -z "$(input_field '.agent_id')" ] || exit 0

deny_tool "harness: code in this project is written by subagents only; dispatch the task with superpowers:subagent-driven-development (one implementer subagent per task, then a reviewer subagent) instead of editing ${rel} from the main session."
