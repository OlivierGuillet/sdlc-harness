#!/usr/bin/env bash
# Tests of the project template, rendered with the real Copier. Nothing is built here.
. "$(dirname "$0")/lib.sh"
need_copier

SOURCES=app/src/main/kotlin

expect_refused() { # expect_refused <question=value>: Copier fails and writes nothing
  local p out; p="$(new_project)"
  if out="$(render "$p" "$1" 2>&1)"; then fail "$1 was accepted"; fi
  # A refusal by the question, not another failure of Copier.
  printf '%s' "$out" | grep -qF "${1%%=*}" || fail "$1: the error does not name the question: $out"
  [ -z "$(ls -A "$p")" ] || fail "$1: files were generated: $(ls -A "$p")"
}

expect_accepted() { # expect_accepted <question=value>
  local p; p="$(new_project)"
  render "$p" "$1" || fail "$1 was refused"
  [ -f "$p/settings.gradle.kts" ] || fail "$1: no project was generated"
}

questions() { # top-level keys of copier.yml that are neither settings nor computed values
  awk '
    function flush() { if (key != "" && !computed) print key }
    /^[A-Za-z_]/ { flush(); key = $0; sub(/:.*/, "", key); computed = (key ~ /^_/) }
    /^  when: *false *$/ { computed = 1 }
    END { flush() }
  ' "$REPO/copier.yml"
}

REQ_android_template_1_1_asks_for_the_seven_questions() {
  [ "$(questions | tr '\n' ' ')" = "platform project_name application_id min_sdk navigation hilt room " ] \
    || fail "questions: $(questions)"
}

REQ_android_template_1_2_offers_android_only() {
  expect_refused platform=ios
  expect_accepted platform=android
}

REQ_android_template_1_3_refuses_an_invalid_application_id() {
  local id
  for id in myapp com.1app com.my-app.x com..x com.example. Com.example.app com.example.class com.example.fun; do
    expect_refused "application_id=$id"
  done
  expect_accepted application_id=com.classes.fun2
}

REQ_android_template_1_3_refuses_a_minimum_sdk_out_of_range() {
  expect_refused min_sdk=23
  expect_refused min_sdk=38
  expect_accepted min_sdk=24
  expect_accepted min_sdk=37
}

REQ_android_template_1_3_refuses_a_project_name_with_other_characters() {
  local name
  for name in 'My "App"' A/B '' ' '; do expect_refused "project_name=$name"; done
  expect_accepted 'project_name=Été 2027'
  expect_accepted project_name=my-app_1
}

REQ_android_template_1_4_uses_the_application_id_and_the_name() {
  local p activity; p="$(new_project)"; activity="$SOURCES/com/example/myapp/MainActivity.kt"
  render "$p" || fail "copier exited $?"
  grep -qxF '    namespace = "com.example.myapp"' "$p/app/build.gradle.kts" || fail "wrong namespace"
  grep -qxF '        applicationId = "com.example.myapp"' "$p/app/build.gradle.kts" || fail "wrong applicationId"
  [ -f "$p/$activity" ] || fail "no $activity"
  grep -qxF 'package com.example.myapp' "$p/$activity" || fail "wrong package"
  grep -q '<string name="app_name".*>My App</string>' "$p/app/src/main/res/values/strings.xml" || fail "wrong label"
  grep -qF 'android:label="@string/app_name"' "$p/app/src/main/AndroidManifest.xml" || fail "the label is not used"
}

# ktlint wants the imports in ASCII order, which depends on the application ID.
REQ_android_template_1_6_sorts_the_imports_for_any_application_id() {
  local p id file
  for id in aa.app org.zoo.app; do
    p="$(new_project)"
    render "$p" "application_id=$id" || fail "copier exited $?"
    find "$p" -name '*.kt' > "$TMP_ROOT/kotlin-files"
    [ -s "$TMP_ROOT/kotlin-files" ] || fail "$id: no Kotlin file"
    while IFS= read -r file; do
      grep '^import ' "$file" | LC_ALL=C sort -c || fail "$id: imports of $(basename "$file") are not sorted"
    done < "$TMP_ROOT/kotlin-files"
  done
}

# In a name such as "Season 2026-2027", lint would ask for a typographic dash.
REQ_android_template_1_6_lets_lint_accept_any_project_name() {
  local p; p="$(new_project)"
  render "$p" "project_name=Season 2026-2027" || fail "copier exited $?"
  grep 'name="app_name"' "$p/app/src/main/res/values/strings.xml" | grep -q 'tools:ignore=".*TypographyDashes' \
    || fail "lint would check the typography of the project name"
}

# lint refuses a version check or a version directory that the minimum SDK makes useless.
REQ_android_template_1_6_fits_the_minimum_sdk() {
  local sdk p res theme
  for sdk in 24 25 26 30 31; do
    p="$(new_project)"
    render "$p" "min_sdk=$sdk" || fail "copier exited $?"
    res="$p/app/src/main/res"; theme="$p/$SOURCES/com/example/myapp/ui/theme/Theme.kt"
    grep -qxF "        minSdk = $sdk" "$p/app/build.gradle.kts" || fail "$sdk: wrong minSdk"
    if [ "$sdk" -lt 26 ]; then set -- mipmap-anydpi-v26; else set -- mipmap-anydpi; fi
    [ "$(cd "$res" && echo mipmap-*)" = "$1" ] || fail "$sdk: icon in $(cd "$res" && echo mipmap-*)"
    [ -f "$res/$1/ic_launcher.xml" ] || fail "$sdk: no icon"
    [ -f "$theme" ] || fail "$sdk: no theme"
    if [ "$sdk" -lt 31 ]; then
      grep -q SDK_INT "$theme" || fail "$sdk: dynamic colours without a version check"
    else
      ! grep -q SDK_INT "$theme" || fail "$sdk: useless version check"
    fi
  done
}

REQ_android_template_1_7_holds_no_path_of_the_machine() {
  local p text found; p="$(new_project)"
  render "$p" || fail "copier exited $?"
  [ -f "$p/.copier-answers.yml" ] || fail "no answers file"
  # Copier records where the template comes from: here a temporary directory, for a real project the public address.
  # The value can go on on the next lines, which then start with a space.
  awk '/^[^ ]/ { skip = /^_src_path:/ } !skip' "$p/.copier-answers.yml" > "$p/answers" \
    && mv "$p/answers" "$p/.copier-answers.yml"
  for text in "$HOME" /Users/ /home/ "$TMP_ROOT" "$(real "$TMP_ROOT")" "$(hostname)"; do
    [ -n "$text" ] || fail "nothing to search for"
    found="$(grep -rlF -e "$text" "$p")"
    [ -z "$found" ] || fail "$text is in: $found"
  done
}

REQ_android_template_5_8_has_one_exception_file_per_security_tool() {
  local p file; p="$(new_project)"
  render "$p" || fail "copier exited $?"
  for file in .gitleaks.toml .mobsf .semgrep-exceptions osv-scanner.toml; do
    [ -f "$p/$file" ] || fail "no $file"
    grep -qF "\`$file\`" "$p/README.md" || fail "the README does not name $file"
  done
  # Without this line, a configuration file replaces the rules of gitleaks and nothing is found.
  grep -qxF 'useDefault = true' "$p/.gitleaks.toml" || fail "gitleaks would run without its default rules"
}

run_case REQ_android_template_1_1_asks_for_the_seven_questions
run_case REQ_android_template_1_2_offers_android_only
run_case REQ_android_template_1_3_refuses_an_invalid_application_id
run_case REQ_android_template_1_3_refuses_a_minimum_sdk_out_of_range
run_case REQ_android_template_1_3_refuses_a_project_name_with_other_characters
run_case REQ_android_template_1_4_uses_the_application_id_and_the_name
run_case REQ_android_template_1_6_sorts_the_imports_for_any_application_id
run_case REQ_android_template_1_6_lets_lint_accept_any_project_name
run_case REQ_android_template_1_6_fits_the_minimum_sdk
run_case REQ_android_template_1_7_holds_no_path_of_the_machine
run_case REQ_android_template_5_8_has_one_exception_file_per_security_tool
finish
