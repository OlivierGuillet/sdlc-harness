#!/usr/bin/env bash
# Stop and SubagentStop hook: runs the project's scripts/check.sh fast when the
# content of the session's checkout changed since the last run, and hands a
# failure back to Claude. State and log live in <git dir>/harness/, or in
# <git dir>/harness/<path>/ for a project in a subdirectory of its repository.
. "$(dirname "$0")/lib.sh"

cwd="$(input_field '.cwd')"
[ -n "$cwd" ] && [ -d "$cwd" ] || cwd="$ROOT"
checkout="$(checkout_root "$cwd")" || exit 0
check_script "$checkout" || exit 0

limit="${HARNESS_CHECK_FAST_TIMEOUT:-}"
case "$limit" in ''|0*|*[!0-9]*) limit=540 ;; esac
scratch=""   # private directory of this run: index, objects, output, timeout flag
check_pid="" # set while the check runs
timer_pid="" # set while the timer runs

# The check and its timer each lead a process group whose ID is their PID.
stop_check() { # the check and its children: SIGTERM, then SIGKILL after 5 seconds
  local i=0
  kill -TERM -- "-$check_pid" 2>/dev/null || return 0
  while [ "$i" -lt 50 ] && kill -0 -- "-$check_pid" 2>/dev/null; do
    sleep 0.1
    i=$((i + 1))
  done
  kill -KILL -- "-$check_pid" 2>/dev/null || true
}

stop_timer() {
  kill -KILL -- "-$timer_pid" 2>/dev/null || true
  timer_pid=""
}

cleanup() { # the check is still running only when the hook was interrupted
  [ -z "$timer_pid" ] || stop_timer
  [ -z "$check_pid" ] || stop_check
  [ -z "$scratch" ] || rm -rf "$scratch"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

# Print the tree hash of the checkout, without the worktrees inside it. Fails
# when git cannot read the content or holds no file of the checkout.
# Works on a copy of the index, and writes the objects it creates, in $scratch:
# neither the real index nor the object database of the repository is touched.
# Call it in a command substitution: it changes the environment.
fingerprint() { # fingerprint <git dir> <path of the checkout in the repository, "" or "dir/">
  local index="$scratch/index" status=0 objects
  # No index before the first "git add": git creates the copy. -p keeps the
  # date, by which git notices an edit made in the second the index was written.
  if [ -f "$1/index" ]; then cp -p "$1/index" "$index" 2>/dev/null || return 1; fi
  objects="$(git -C "$checkout" rev-parse --git-path objects 2>/dev/null)" || return 1
  case "$objects" in /*) ;; *) objects="$checkout/$objects" ;; esac
  # A quoted path may hold the ":" that separates two paths.
  objects="\"$(printf '%s' "$objects" | sed 's/["\\]/\\&/g')\""
  mkdir "$scratch/objects" 2>/dev/null || return 1
  export GIT_INDEX_FILE="$index" GIT_OBJECT_DIRECTORY="$scratch/objects"
  export GIT_ALTERNATE_OBJECT_DIRECTORIES="$objects${GIT_ALTERNATE_OBJECT_DIRECTORIES:+:$GIT_ALTERNATE_OBJECT_DIRECTORIES}"
  # Status 1 only says that git also ignores an excluded path; the index is
  # complete. Real failures, with --no-ignore-errors, end with 128.
  git -C "$checkout" add -A --no-ignore-errors \
    -- . ':(exclude).claude/worktrees' ':(exclude).worktrees' >/dev/null 2>&1 || status=$?
  [ "$status" -le 1 ] || return 1
  git -C "$checkout" write-tree --prefix="$2" 2>/dev/null
}

content=""
if git_dir="$(git -C "$checkout" rev-parse --absolute-git-dir 2>/dev/null)" \
  && prefix="$(git -C "$checkout" rev-parse --show-prefix 2>/dev/null)" \
  && state_dir="$git_dir/harness${prefix:+/${prefix%/}}" \
  && mkdir -p "$state_dir" 2>/dev/null \
  && scratch="$(mktemp -d "$state_dir/check-fast.tmp.XXXXXX" 2>/dev/null)"; then
  # Only a hook killed with SIGKILL leaves its scratch directory behind.
  find "$state_dir" -maxdepth 1 -name 'check-fast.tmp.*' -mmin +60 -exec rm -rf {} + 2>/dev/null || true
  content="$(fingerprint "$git_dir" "$prefix")" || content=""
  rm -rf "$scratch/index" "$scratch/objects"
fi

if [ -n "$content" ]; then
  state="$state_dir/check-fast.state"
  log="$state_dir/check-fast.log"
  [ "$content" != "$(cat "$state" 2>/dev/null || true)" ] || exit 0
else
  # Nothing tells whether the content changed: run at every turn, but never
  # block twice in a row.
  [ "$(input_field '.stop_hook_active')" != true ] || exit 0
  [ -z "$scratch" ] || rm -rf "$scratch"
  scratch="$(mktemp -d "${TMPDIR:-/tmp}/check-fast.XXXXXX")" || exit 0
  state=""
  log="$scratch.log"
fi

# bash reports killed jobs on standard error: silence it from here on.
exec 2>/dev/null

set -m # one process group per background job
(cd "$checkout" && exec ./scripts/check.sh fast) </dev/null >"$scratch/output" 2>&1 &
check_pid=$!
# The timer stops the check by itself, so the limit holds even without the hook.
(sleep "$limit" && { : > "$scratch/timed-out"; stop_check; }) </dev/null >/dev/null 2>&1 &
timer_pid=$!
set +m

status=0
wait "$check_pid" || status=$?
timed_out=""
if [ -e "$scratch/timed-out" ]; then
  timed_out=1
  wait "$timer_pid" || true # it may still be stopping children of the check
  timer_pid=""
else
  stop_timer
fi
check_pid="" # what a finished check left running, such as a build daemon, stays

message=""
if [ -n "$timed_out" ]; then
  message="$(jq -n --arg m "harness check: scripts/check.sh fast was stopped after $limit seconds and did not finish. Log: $log" \
    '{systemMessage: $m}')"
elif [ "$status" -ne 0 ]; then
  # tail -c only keeps tail_chars fast on a huge log: 32000 bytes hold 8000 characters.
  message="$(jq -n --arg r "harness check: scripts/check.sh fast failed (exit $status). Fix the failures below (in the main session, dispatch a subagent for code changes), or tell the user why they cannot be fixed now.

$(tail -c 32000 "$scratch/output" | tail_chars 8000)

Full log: $log" '{decision: "block", reason: $r}')"
fi

# Overlapping runs each publish a whole log. Outside git, only one that a message names.
if [ -n "$state" ] || [ -n "$message" ]; then mv -f "$scratch/output" "$log" || true; fi
[ -z "$message" ] || printf '%s\n' "$message"
[ -z "$state" ] || printf '%s\n' "$content" > "$state" || true
