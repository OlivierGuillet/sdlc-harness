#!/usr/bin/env bash
# PostToolUse hook (Write|Edit|MultiEdit): formats the edited file with the
# project's scripts/check.sh, run from the checkout that holds the file.
. "$(dirname "$0")/lib.sh"

file="$(input_field '.tool_input.file_path')"
[ -n "$file" ] && [ -f "$file" ] || exit 0

dir="$(real_dir "$(dirname "$file")")" || exit 0
proot="$(real_dir "$ROOT")" || exit 0
case "$dir" in
  "$proot"|"$proot"/*) ;;
  *) exit 0 ;;
esac

checkout="$(checkout_root "$dir")" || exit 0
check_script "$checkout" || exit 0

path="$dir/$(basename "$file")"
rel="${path#"$checkout"/}"

status=0
out="$(cd "$checkout" && ./scripts/check.sh format "$rel" </dev/null 2>&1)" || status=$?
[ "$status" -ne 0 ] || exit 0

{
  printf 'harness format: scripts/check.sh format %s failed (exit %s)\n' "$rel" "$status"
  printf '%s\n' "$out" | tail_chars 8000
} >&2
exit 2
