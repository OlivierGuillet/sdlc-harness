#!/usr/bin/env bash
# PreToolUse (blocking, Bash): refuse `git commit` while the branch is main or
# master. The command is never evaluated: it is split into segments and words
# only, and every uncertainty (no repo, detached HEAD, unbalanced quotes)
# allows the command.
#
# Known fail-open forms (this is a safety net, not an airtight barrier):
#   - subshells ( ... ) and `bash -c "..."`
#   - `env git commit` and a leading VAR=value before git
#   - --git-dir=... and other options that move the repository
#   - git reached through a pipe, or through an alias
#   - cd targets that cannot be resolved here (~, -, variables)
. "$(dirname "$0")/lib.sh"

cmd="$(input_field '.tool_input.command')"
[ -n "$cmd" ] || exit 0

dir="$(input_field '.cwd')"
[ -n "$dir" ] || dir="$ROOT"

resolve() { # resolve <path> [base]: absolute path, relative ones taken from base (default $dir)
  case "$1" in
    /*) printf '%s' "$1" ;;
    *) printf '%s/%s' "${2:-$dir}" "$1" ;;
  esac
}

check_segment() { # check_segment <segment>: sets $dir on cd, denies on a commit on main/master
  # Tokenise only the prefix up to the subcommand when it is a commit: quotes
  # after it (heredoc, ; or newline inside the message) may be unbalanced.
  local text="$1" words=() w split
  local prefix_re="^[[:space:]]*git([[:space:]]+(-C[[:space:]]+(\"[^\"]*\"|'[^']*'|[^[:space:]]+)|-c[[:space:]]+[^[:space:]]+|--?[^[:space:]]+))*[[:space:]]+commit([[:space:]]|\$)"
  if [[ "$text" =~ $prefix_re ]]; then text="${BASH_REMATCH[0]}"; fi
  split="$(printf '%s\n' "$text" | xargs -n1 printf '%s\n' 2>/dev/null)" || return 0
  while IFS= read -r w; do words+=("$w"); done <<EOF2
$split
EOF2
  [ "${#words[@]}" -gt 0 ] || return 0

  if [ "${words[0]}" = "cd" ]; then
    [ "${#words[@]}" -ge 2 ] && dir="$(resolve "${words[1]}")"
    return 0
  fi
  [ "${words[0]}" = "git" ] || return 0

  local i=1 gdir="$dir" n="${#words[@]}"
  while [ "$i" -lt "$n" ]; do
    case "${words[$i]}" in
      -C) i=$((i + 1)); [ "$i" -lt "$n" ] || return 0; gdir="$(resolve "${words[$i]}" "$gdir")" ;;
      -c) i=$((i + 1)) ;;
      -*) ;;
      *) break ;;
    esac
    i=$((i + 1))
  done
  [ "$i" -lt "$n" ] && [ "${words[$i]}" = "commit" ] || return 0

  local branch
  branch="$(git -C "$gdir" symbolic-ref --short -q HEAD 2>/dev/null)" || return 0
  case "$branch" in
    main|master)
      deny_tool "harness: no commits on ${branch} in a harness project. Create a feature branch or switch to one in a separate command first (git switch -c feat/<name>), then commit; the branch is read before the command runs, so switch and commit in one command is refused. Or work in a worktree (superpowers:using-git-worktrees); ${branch} only receives merges the owner asks for."
      ;;
  esac
}

while IFS= read -r seg || [ -n "$seg" ]; do
  check_segment "$seg"
done < <(printf '%s' "$cmd" | sed -E 's/(&&|\|\||;)/\
/g')
exit 0
