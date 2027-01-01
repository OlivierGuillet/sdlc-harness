#!/usr/bin/env bash
# Tests of "copier update" between two versions of the project template, with the real Copier.
# The versions are tags of a temporary repository.
. "$(dirname "$0")/lib.sh"
need_copier
isolate_git

ANSWERS=.copier-answers.yml
ANSWERS_TEMPLATE='{{ _copier_conf.answers_file }}.jinja'

# The last commit whose template had no iOS project.
BEFORE_IOS=302ac1c

# The files that the template keeps up to date, for the Android cases, then for those of iOS. Every other file
# belongs to the project: a new template file goes either here or in _exclude of copier.yml.
PLATFORM=android
TOOLING_FILES="$ANSWERS
.editorconfig
.github/dependabot.yml
.github/workflows/ci.yml
config/detekt.yml
gradle/quality.gradle.kts
lint.xml
scripts/check.sh"
use_ios() {
  PLATFORM=ios
  TOOLING_FILES="$ANSWERS
.github/dependabot.yml
.github/workflows/ci.yml
.swift-format
.swiftlint.yml
scripts/check.sh"
}

release() { # release <template> <version>: commits the changes, tags them and moves the branch v1, as a real release
  commit_all "$1" "Version $2" && git -C "$1" tag "$2" && git -C "$1" branch -q -f v1
}

released_template() { # prints a copy of the template of the working tree, released as v1.0.0
  local template source
  template="$(mktemp -d "$TMP_ROOT/release.XXXXXX")/the template"
  source="$(template_repository)" && cp -R "$source" "$template" || return 1
  git -C "$template" config user.name t; git -C "$template" config user.email t@t
  git -C "$template" tag v1.0.0 && git -C "$template" branch -q v1 || return 1
  printf '%s' "$template"
}

generated_project() { # generated_project <template> [question=value ...]: prints a committed project of $PLATFORM
  local template="$1" project; shift
  project="$(new_project)"
  generate "$template" "$project" "platform=$PLATFORM" "$@" >&2 && git_repo "$project" || return 1
  git -C "$project" config user.name t; git -C "$project" config user.email t@t
  commit_all "$project" "Generate the project" || return 1
  printf '%s' "$project"
}

update() { # update <project>: to the latest version of its template
  (cd "$1" && isolated_copier update --defaults --quiet) || fail "copier update exited $?"
}

template_file() { # template_file <template> <tooling file>: its path in the template
  if [ "$2" = "$ANSWERS" ]; then set -- "$1" "$ANSWERS_TEMPLATE"; fi
  printf '%s' "$1/project/$PLATFORM/$2"
}

edit_second_line() { # edit_second_line <file> <awk action>: keeps the mode of the file
  awk "NR == 2 { $2 } { print }" "$1" > "$TMP_ROOT/edited" && cat "$TMP_ROOT/edited" > "$1"
}

is_tooling() { printf '%s\n' "$TOOLING_FILES" | grep -qxF -e "$1"; }

files() { # files <project>: its files, one per line
  (cd "$1" && find . -type f ! -path './.git/*' | sed 's|^\./||' | LC_ALL=C sort)
}

applies_tooling_changes() {
  local template project file
  template="$(released_template)" || fail "no template"
  project="$(generated_project "$template")" || fail "no project"
  for file in $TOOLING_FILES; do
    # Copier writes the answers itself. The project can change the other files.
    [ "$file" = "$ANSWERS" ] || echo "# project" >> "$project/$file"
    edit_second_line "$(template_file "$template" "$file")" 'print "# template"' || fail "the template has no $file"
  done
  commit_all "$project" "Change the tooling"
  release "$template" v1.1.0
  update "$project"
  for file in $TOOLING_FILES; do
    [ "$(sed -n 2p "$project/$file")" = "# template" ] || fail "the change of the template is not in $file"
    [ "$file" = "$ANSWERS" ] || [ "$(tail -n 1 "$project/$file")" = "# project" ] \
      || fail "the change of the project is no longer in $file"
  done
}

REQ_android_template_4_1_applies_tooling_changes() { applies_tooling_changes; }
REQ_ios_template_4_1_applies_tooling_changes() { use_ios; applies_tooling_changes; }

REQ_android_template_4_2_touches_no_project_file() {
  local template project latest file changed
  local features="navigation=true hilt=true room=true"
  template="$(released_template)" || fail "no template"
  # shellcheck disable=SC2086
  project="$(generated_project "$template" $features)" || fail "no project"
  echo "# project" >> "$project/gradle/libs.versions.toml"
  commit_all "$project" "Change a library version"

  (cd "$template/project/android" && find . -type f) > "$TMP_ROOT/template-files"
  while IFS= read -r file; do
    file="${file#./}"
    is_tooling "$file" || [ "$file" = "$ANSWERS_TEMPLATE" ] || echo "# template" >> "$template/project/android/$file"
  done < "$TMP_ROOT/template-files"
  git -C "$template" rm -q -f project/android/app/proguard-rules.pro || fail "no file to remove from the template"
  echo "<resources />" > "$template/project/android/app/src/main/res/values/dimens.xml"
  release "$template" v1.1.0

  # Without this, the test would prove nothing about a file that the new version does not change.
  latest="$(new_project)"
  # shellcheck disable=SC2086
  generate "$template" "$latest" $features || fail "no project of the new version"
  [ -f "$latest/app/src/main/res/values/dimens.xml" ] || fail "the new version adds no file"
  for file in $(files "$project"); do
    is_tooling "$file" || ! cmp -s "$project/$file" "$latest/$file" || fail "the new version does not change $file"
  done

  update "$project"
  changed="$(git -C "$project" status --porcelain --untracked-files=all --ignored)"
  [ "$changed" = " M $ANSWERS" ] || fail "changed by the update: $changed"
}

REQ_ios_template_4_2_touches_no_project_file() {
  use_ios
  local template project latest file changed xcode="{{ project_name }}.xcodeproj"
  local answers=("project_name=Été 2-b" navigation=true swiftdata=true)
  template="$(released_template)" || fail "no template"
  project="$(generated_project "$template" "${answers[@]}")" || fail "no project"
  echo "// project" >> "$project/App/RootView.swift"
  commit_all "$project" "Change a view"

  (cd "$template/project/ios" && find . -type f) > "$TMP_ROOT/template-files"
  while IFS= read -r file; do
    file="${file#./}"
    is_tooling "$file" || [ "$file" = "$ANSWERS_TEMPLATE" ] || echo "# template" >> "$template/project/ios/$file"
  done < "$TMP_ROOT/template-files"
  git -C "$template" rm -q -f project/ios/AppTests/LocalizationTests.swift || fail "no file to remove from the template"
  for file in App/New.swift AppTests/NewTests.swift "$xcode/New.xctestplan"; do
    echo "// template" > "$template/project/ios/$file"
  done
  release "$template" v1.1.0

  # Without this, the test would prove nothing about a file that the new version does not change.
  latest="$(new_project)"
  generate "$template" "$latest" platform=ios "${answers[@]}" || fail "no project of the new version"
  for file in App/New.swift AppTests/NewTests.swift "Été 2-b.xcodeproj/New.xctestplan"; do
    [ -f "$latest/$file" ] || fail "the new version does not add $file"
  done
  files "$project" > "$TMP_ROOT/project-files"
  while IFS= read -r file; do
    is_tooling "$file" || ! cmp -s "$project/$file" "$latest/$file" || fail "the new version does not change $file"
  done < "$TMP_ROOT/project-files"

  update "$project"
  changed="$(git -C "$project" status --porcelain --untracked-files=all --ignored)"
  [ "$changed" = " M $ANSWERS" ] || fail "changed by the update: $changed"
}

REQ_android_template_4_2_does_not_bring_back_a_deleted_file() {
  local template project file test_directory=app/src/test/kotlin
  template="$(released_template)" || fail "no template"
  project="$(generated_project "$template")" || fail "no project"
  git -C "$project" rm -q .github/dependabot.yml "$test_directory/com/example/myapp/ThemeTest.kt" \
    || fail "the project does not have the files to delete"
  commit_all "$project" "Delete two files"
  for file in .github/dependabot.yml "$test_directory/{{ package_path }}/ThemeTest.kt.jinja"; do
    echo "# template" >> "$template/project/android/$file"
  done
  release "$template" v1.1.0
  update "$project"
  for file in .github/dependabot.yml "$test_directory/com/example/myapp/ThemeTest.kt"; do
    [ ! -e "$project/$file" ] || fail "the update brought back $file"
  done
}

REQ_ios_template_4_2_does_not_bring_back_a_deleted_file() {
  use_ios
  local template project file
  template="$(released_template)" || fail "no template"
  project="$(generated_project "$template")" || fail "no project"
  git -C "$project" rm -q .github/dependabot.yml AppTests/RootViewTests.swift || fail "the project does not have the files to delete"
  commit_all "$project" "Delete two files"
  for file in .github/dependabot.yml AppTests/RootViewTests.swift; do
    [ -f "$template/project/ios/$file" ] || fail "the template has no $file"
    echo "# template" >> "$template/project/ios/$file"
  done
  release "$template" v1.1.0
  update "$project"
  for file in .github/dependabot.yml AppTests/RootViewTests.swift; do
    [ ! -e "$project/$file" ] || fail "the update brought back $file"
  done
}

# The first version holds the answers file only, so that the update to the second one creates every
# file that _exclude does not name: these must be the tooling files, whatever the answers are.
start_with_the_answers_only() { # start_with_the_answers_only <released template>: v1.0.0 has no other file
  rm -rf "$TMP_ROOT/all files"; : > "$TMP_ROOT/projects" # of the other platform
  git -C "$1" tag -d v1.0.0 >/dev/null
  mv "$1/project/$PLATFORM" "$TMP_ROOT/all files" && mkdir "$1/project/$PLATFORM"
  cp "$TMP_ROOT/all files/$ANSWERS_TEMPLATE" "$1/project/$PLATFORM/"
  release "$1" v1.0.0
}

expect_tooling_files_only() { # expect_tooling_files_only <template>: v1.1.0 creates them in $TMP_ROOT/projects, and nothing else
  local project created
  cp -R "$TMP_ROOT/all files/." "$1/project/$PLATFORM"
  release "$1" v1.1.0
  while IFS= read -r project; do
    update "$project"
    created="$(files "$project")"
    [ "$created" = "$TOOLING_FILES" ] || fail "neither a tooling file nor in _exclude (>), or in both (<):
$(diff <(echo "$TOOLING_FILES") <(echo "$created"))"
  done < "$TMP_ROOT/projects"
}

REQ_android_template_4_2_every_template_file_is_classified() {
  local template answers min_sdk=31
  template="$(released_template)" || fail "no template"
  start_with_the_answers_only "$template"
  for answers in {false,true}" "{false,true}" "{false,true}; do
    # shellcheck disable=SC2086
    set -- $answers
    # Some files depend on the minimum SDK too.
    if [ "$min_sdk" = 31 ]; then min_sdk=24; else min_sdk=31; fi
    generated_project "$template" navigation="$1" hilt="$2" room="$3" min_sdk="$min_sdk" \
      >> "$TMP_ROOT/projects" || fail "no project"
    echo >> "$TMP_ROOT/projects"
  done
  expect_tooling_files_only "$template"
}

REQ_ios_template_4_2_every_template_file_is_classified() {
  use_ios
  local template name navigation swiftdata
  template="$(released_template)" || fail "no template"
  start_with_the_answers_only "$template"
  # A pattern that depends on the name of the project must fit any name.
  for name in "My App" "Été 2-b"; do
    for navigation in false true; do
      for swiftdata in false true; do
        generated_project "$template" "project_name=$name" navigation="$navigation" swiftdata="$swiftdata" \
          >> "$TMP_ROOT/projects" || fail "no project"
        echo >> "$TMP_ROOT/projects"
      done
    done
  done
  expect_tooling_files_only "$template"
}

REQ_android_template_4_3_leaves_conflict_markers() {
  local template project conflict
  template="$(released_template)" || fail "no template"
  project="$(generated_project "$template")" || fail "no project"
  edit_second_line "$project/scripts/check.sh" '$0 = "# project"'
  commit_all "$project" "Change the check script"
  edit_second_line "$template/project/android/scripts/check.sh" '$0 = "# template"'
  release "$template" v1.1.0
  update "$project"
  conflict="$(sed -n '/^<<<<<<< /,/^>>>>>>> /p' "$project/scripts/check.sh" | cut -d' ' -f1,2 | tr '\n' ' ')"
  [ "$conflict" = "<<<<<<< before # project ======= # template >>>>>>> after " ] || fail "conflict: $conflict"
}

REQ_android_template_4_4_records_the_tag() {
  local template project
  template="$(released_template)" || fail "no template"
  project="$(generated_project "$template")" || fail "no project"
  grep -qxF '_commit: v1.0.0' "$project/$ANSWERS" || fail "generated: $(grep _commit "$project/$ANSWERS")"
  echo "# template" >> "$template/project/android/lint.xml"
  release "$template" v1.1.0
  [ "$(git -C "$template" rev-parse v1)" = "$(git -C "$template" rev-parse v1.1.0)" ] || fail "v1 is elsewhere"
  update "$project"
  grep -qxF '_commit: v1.1.0' "$project/$ANSWERS" || fail "updated: $(grep _commit "$project/$ANSWERS")"
}

# Every Android project made before iOS gets this update.
REQ_ios_template_1_10_updates_an_android_project_without_ios() {
  git -C "$REPO" cat-file -e "$BEFORE_IOS^{commit}" 2>/dev/null || fail "this clone does not hold the commit $BEFORE_IOS"
  local template latest project features fresh file
  latest="$(template_repository)" || fail "no template"
  template="$(new_project)"; git_repo "$template"
  git -C "$REPO" archive "$BEFORE_IOS" copier.yml project | tar -xf - -C "$template" || fail "no template of $BEFORE_IOS"
  [ ! -e "$template/project/ios" ] || fail "$BEFORE_IOS already offers iOS"
  release "$template" v1.0.1
  : > "$TMP_ROOT/projects"
  for features in false true; do
    generated_project "$template" navigation="$features" hilt="$features" room="$features" >> "$TMP_ROOT/projects" || fail "no project"
    echo >> "$TMP_ROOT/projects"
  done
  rm -rf "$template/copier.yml" "$template/project"
  cp -R "$latest/copier.yml" "$latest/project" "$template/"
  release "$template" v1.1.0
  while IFS= read -r project; do
    update "$project"
    git -C "$project" -c core.quotePath=false status --porcelain --untracked-files=all --ignored > "$TMP_ROOT/changes"
    [ -s "$TMP_ROOT/changes" ] || fail "the update did nothing"
    while IFS= read -r file; do
      is_tooling "${file:3}" || fail "changed by the update, but not an Android tooling file: $file"
    done < "$TMP_ROOT/changes"

    # The tooling is the one of a new project with the same answers.
    features="$(yaml "$project/$ANSWERS" .navigation)"
    fresh="$(generated_project "$template" navigation="$features" hilt="$features" room="$features")" || fail "no new project"
    for file in $TOOLING_FILES; do
      [ ! -e "$project/$file" ] && [ ! -e "$fresh/$file" ] || cmp "$project/$file" "$fresh/$file" ||
        fail "not the same as in a new project: $file"
    done
    expect_yaml "$project/$ANSWERS" '[keys[] | select(. == "bundle_id" or . == "min_ios" or . == "swiftdata")]' '[]'
  done < "$TMP_ROOT/projects"
}

run_case REQ_android_template_4_1_applies_tooling_changes
run_case REQ_android_template_4_2_touches_no_project_file
run_case REQ_android_template_4_2_does_not_bring_back_a_deleted_file
run_case REQ_android_template_4_2_every_template_file_is_classified
run_case REQ_android_template_4_3_leaves_conflict_markers
run_case REQ_android_template_4_4_records_the_tag
run_case REQ_ios_template_4_1_applies_tooling_changes
run_case REQ_ios_template_4_2_touches_no_project_file
run_case REQ_ios_template_4_2_does_not_bring_back_a_deleted_file
run_case REQ_ios_template_4_2_every_template_file_is_classified
# A clone may lack the old commit. The CI must have it: there, the case fails.
if [ -n "${CI:-}" ] || git -C "$REPO" cat-file -e "$BEFORE_IOS^{commit}" 2>/dev/null; then
  run_case REQ_ios_template_1_10_updates_an_android_project_without_ios
else
  echo "skip REQ_ios_template_1_10_updates_an_android_project_without_ios: this clone does not hold $BEFORE_IOS"
fi
finish
