#!/usr/bin/env bash
# Stop (blocking): do not let a turn end when architecture manifests have
# uncommitted changes and no ADR under docs/adr/ was added or modified.
# It blocks once for the same manifests in a turn. stop_hook_active does not
# tell which Stop hook blocked, so the manifests it blocked for are recorded in
# require-adr.state (see harness_state_dir).
. "$(dirname "$0")/lib.sh"

record="$(harness_state_dir "$ROOT")/require-adr.state" || exit 0

changed="$(git -C "$ROOT" status --porcelain --untracked-files=all 2>/dev/null \
  | cut -c4- | sed -e 's/^.* -> //' -e 's/^"//' -e 's/"$//')"

manifests=""
adr_touched=0
while IFS= read -r p; do
  [ -n "$p" ] || continue
  case "$p" in
    docs/adr/*.md) adr_touched=1; continue ;;
  esac
  case "$(basename "$p")" in
    Package.swift|project.xcproj|project.pbxproj|Podfile|Cartfile|build.gradle|build.gradle.kts|settings.gradle|settings.gradle.kts|libs.versions.toml|package.json)
      manifests="${manifests}${manifests:+, }${p}" ;;
  esac
done <<< "$changed"

if [ -z "$manifests" ] || [ "$adr_touched" -eq 1 ]; then
  rm -f "$record" 2>/dev/null || true
  exit 0
fi

active="$(input_field '.stop_hook_active')"
if [ "$active" = true ] && [ "$manifests" = "$(cat "$record" 2>/dev/null || true)" ]; then exit 0; fi

# Without a record the next stop could not be told from this one: never block
# again in the same turn.
if ! { mkdir -p "$(dirname "$record")" && printf '%s\n' "$manifests" > "$record"; } 2>/dev/null; then
  [ "$active" != true ] || exit 0
fi

jq -n --arg r "harness: architecture manifests changed (${manifests}) but no ADR was added or updated in docs/adr/. Use the adr skill to record the decision (docs/adr/NNNN-title.md) before finishing." \
  '{decision: "block", reason: $r}'
exit 0
