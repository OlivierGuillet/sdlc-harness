#!/usr/bin/env bash
# Stop and SubagentStop hook: runs the project's scripts/check.sh fast when the
# content of the session's checkout changed since the last run, and hands a
# failure back to Claude. State and log live in <git dir>/harness/.
. "$(dirname "$0")/lib.sh"

cwd="$(input_field '.cwd')"
[ -n "$cwd" ] && [ -d "$cwd" ] || cwd="$ROOT"
checkout="$(checkout_root "$cwd")" || exit 0
check_script "$checkout" || exit 0

limit="${HARNESS_CHECK_FAST_TIMEOUT:-540}"
scratch=""
check_pid=""
timer_pid=""

# The check and its timer each lead a process group whose ID is their PID.
stop_check() { # the check and its children: SIGTERM, then SIGKILL after 5 seconds
  local i=0
  [ -n "$check_pid" ] || return 0
  kill -TERM -- "-$check_pid" 2>/dev/null || return 0
  while [ "$i" -lt 50 ] && kill -0 -- "-$check_pid" 2>/dev/null; do
    sleep 0.1
    i=$((i + 1))
  done
  kill -KILL -- "-$check_pid" 2>/dev/null || true
}

cleanup() {
  [ -z "$timer_pid" ] || kill -KILL -- "-$timer_pid" 2>/dev/null || true
  stop_check
  [ -z "$scratch" ] || rm -rf "$scratch"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

# Print the tree hash of the whole work tree, without the worktrees inside it.
# Works on a copy of the index in $scratch, so the real one is never touched.
fingerprint() { # fingerprint <git dir>
  local index="$scratch/index" status=0
  # No index before the first "git add": git creates the copy. -p keeps the
  # date, by which git notices an edit made in the second the index was written.
  if [ -f "$1/index" ]; then cp -p "$1/index" "$index" 2>/dev/null || return 1; fi
  # Status 1 only says that git also ignores an excluded path; the index is
  # complete. Real failures, with --no-ignore-errors, end with 128.
  GIT_INDEX_FILE="$index" git -C "$checkout" add -A --no-ignore-errors \
    -- ':(exclude).claude/worktrees' ':(exclude).worktrees' >/dev/null 2>&1 || status=$?
  [ "$status" -le 1 ] || return 1
  GIT_INDEX_FILE="$index" git -C "$checkout" write-tree 2>/dev/null
}

content=""
if git_dir="$(git -C "$checkout" rev-parse --absolute-git-dir 2>/dev/null)" \
  && mkdir -p "$git_dir/harness" 2>/dev/null \
  && scratch="$(mktemp -d "$git_dir/harness/tmp.XXXXXX" 2>/dev/null)"; then
  content="$(fingerprint "$git_dir")" || content=""
  rm -rf "$scratch"
fi

if [ -n "$content" ]; then
  state="$git_dir/harness/check-fast.state"
  log="$git_dir/harness/check-fast.log"
  [ "$content" != "$(cat "$state" 2>/dev/null || true)" ] || exit 0
else
  # Nothing tells whether the content changed: run at every turn, but never
  # block twice in a row.
  [ "$(input_field '.stop_hook_active')" != true ] || exit 0
  state=""
  log="$(mktemp "${TMPDIR:-/tmp}/check-fast.XXXXXX")" || exit 0
fi

# bash reports killed jobs on standard error: silence it from here on.
exec 2>/dev/null

timed_out=""
trap 'timed_out=1' USR1 # sent by the timer; interrupts "wait"
set -m                  # one process group per background job
(cd "$checkout" && exec ./scripts/check.sh fast) </dev/null >"$log" 2>&1 &
check_pid=$!
(sleep "$limit" && kill -USR1 "$$") </dev/null >/dev/null 2>&1 &
timer_pid=$!
set +m

status=0
wait "$check_pid" || status=$?
[ -z "$timed_out" ] || stop_check
[ -z "$state" ] || printf '%s\n' "$content" > "$state" || true

if [ -n "$timed_out" ]; then
  jq -n --arg m "harness check: scripts/check.sh fast was stopped after $limit seconds and did not finish. Log: $log" \
    '{systemMessage: $m}'
  exit 0
fi

if [ "$status" -eq 0 ]; then
  [ -n "$state" ] || rm -f "$log"
  exit 0
fi

# tail -c only keeps tail_chars fast on a huge log: 32000 bytes hold 8000 characters.
jq -n --arg r "harness check: scripts/check.sh fast failed (exit $status). Fix the failures below, or tell the user why they cannot be fixed now.

$(tail -c 32000 "$log" | tail_chars 8000)

Full log: $log" '{decision: "block", reason: $r}'
