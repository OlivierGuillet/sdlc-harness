#!/usr/bin/env bash
# Tests of the project template, rendered with the real Copier. Nothing is built here.
. "$(dirname "$0")/lib.sh"
need_copier

SOURCES=app/src/main/kotlin

expect_refused() { # expect_refused <question=value> [question=value ...]: Copier refuses the first one and writes nothing
  local p out; p="$(new_project)"
  if out="$(render "$p" "$@" 2>&1)"; then fail "$1 was accepted"; fi
  # A refusal by the question, not another failure of Copier.
  printf '%s' "$out" | grep -qF "${1%%=*}" || fail "$1: the error does not name the question: $out"
  [ -z "$(ls -A "$p")" ] || fail "$1: files were generated: $(ls -A "$p")"
}

expect_accepted() { # expect_accepted <question=value>
  local p; p="$(new_project)"
  render "$p" "$1" || fail "$1 was refused"
  [ -f "$p/settings.gradle.kts" ] || fail "$1: no project was generated"
}

expect_file() { # expect_file <true|false> <project> <path>: the file exists, or not
  if "$1"; then
    [ -f "$2/$3" ] || fail "$COMBINATION: no $3"
  else
    [ ! -e "$2/$3" ] || fail "$COMBINATION: unexpected $3"
  fi
}

expect_text() { # expect_text <true|false> <project> <path> <text>: the file holds the text, or not
  [ -f "$2/$3" ] || fail "$COMBINATION: no $3"
  if "$1"; then
    grep -qF -e "$4" "$2/$3" || fail "$COMBINATION: $3 does not hold $4"
  else
    ! grep -qF -e "$4" "$2/$3" || fail "$COMBINATION: $3 holds $4"
  fi
}

expect_clean_text() { # expect_clean_text <project>: no template code and no double blank line left by a condition
  local found
  # ${{ }} belongs to GitHub Actions, not to Copier.
  found="$(cd "$1" && grep -rnIF -e '{%' -e '{{' . | grep -v '^\./\.github/workflows/.*\${{')"
  [ -z "$found" ] || fail "template code is left: $found"
  found="$(find "$1" \( -name '*.kt' -o -name '*.kts' -o -name '*.swift' \) -exec awk '
    FNR == 1 { blank = 0 }
    /^[ \t]*$/ { if (++blank == 2) print FILENAME ":" FNR; next }
    { blank = 0 }
  ' {} +)"
  [ -z "$found" ] || fail "consecutive blank lines: $found"
}

catalog_accessors() { # catalog_accessors <catalog>: how the build files name its libraries and plugins
  awk '
    /^\[/ { prefix = ($0 == "[libraries]") ? "libs." : ($0 == "[plugins]") ? "libs.plugins." : ""; next }
    prefix != "" && / = / { gsub(/-/, ".", $1); print prefix $1 }
  ' "$1" | LC_ALL=C sort
}

catalog_versions() { # catalog_versions <catalog>
  awk '/^\[/ { versions = ($0 == "[versions]"); next } versions && / = / { print $1 }' "$1" | LC_ALL=C sort
}

questions() { # questions <platform>: top-level keys of copier.yml that it is asked, without settings and computed values
  awk -v platform="$1" '
    function flush() { if (key != "" && !computed) print key }
    /^[A-Za-z_]/ { flush(); key = $0; sub(/:.*/, "", key); computed = (key ~ /^_/) }
    /^  when: *false *$/ { computed = 1 }
    /^  when: .*platform ==/ && index($0, "\047" platform "\047") == 0 { computed = 1 }
    END { flush() }
  ' "$REPO/copier.yml"
}

REQ_android_template_1_1_asks_for_the_eight_questions() {
  [ "$(questions android | tr '\n' ' ')" = "platform project_name application_id min_sdk navigation hilt room sonar " ] \
    || fail "questions: $(questions android)"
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

# COMBINATION names the case in the messages of expect_file and expect_text.
expect_features_only() { # expect_features_only <project> <navigation> <hilt> <room>
  local p="$1" navigation="$2" hilt="$3" room="$4" both=false ksp=false file text used
  local main="$SOURCES/com/example/myapp" tests=app/src/test/kotlin/com/example/myapp
  local catalog=gradle/libs.versions.toml
  if "$hilt" && "$room"; then both=true; fi
  if "$hilt" || "$room"; then ksp=true; fi

  for file in "$main/ui/navigation/Destination.kt" "$main/ui/navigation/NavigationState.kt" "$tests/NavigationTest.kt" \
    app/src/main/res/drawable/ic_home.xml app/src/main/res/drawable/ic_favorite.xml \
    app/src/main/res/drawable/ic_profile.xml; do
    expect_file "$navigation" "$p" "$file"
  done
  expect_text "$navigation" "$p" "$main/ui/MainScreen.kt" NavigationSuiteScaffold
  for text in home_title favorites_title favorites_screen profile_title profile_screen; do
    expect_text "$navigation" "$p" app/src/main/res/values/strings.xml "\"$text\""
  done

  expect_file "$hilt" "$p" "$main/App.kt"
  expect_text "$hilt" "$p" "$main/MainActivity.kt" @AndroidEntryPoint
  expect_text "$hilt" "$p" app/src/main/AndroidManifest.xml 'android:name=".App"'

  for file in "$main/data/SampleEntity.kt" "$main/data/SampleDao.kt" "$main/data/AppDatabase.kt" \
    "$tests/SampleDaoTest.kt"; do
    expect_file "$room" "$p" "$file"
  done

  expect_file "$both" "$p" "$main/di/DatabaseModule.kt"
  expect_file "$both" "$p" "$tests/InjectionTest.kt"
  expect_text "$both" "$p" "$catalog" hilt-android-testing

  expect_text "$navigation" "$p" "$catalog" navigation3
  expect_text "$navigation" "$p" "$catalog" kotlinx-serialization
  expect_text "$hilt" "$p" "$catalog" com.google.dagger
  expect_text "$room" "$p" "$catalog" androidx.room
  expect_text "$ksp" "$p" "$catalog" ksp
  for file in build.gradle.kts app/build.gradle.kts; do
    expect_text "$navigation" "$p" "$file" 'alias(libs.plugins.kotlin.serialization)'
    expect_text "$hilt" "$p" "$file" 'alias(libs.plugins.hilt)'
    expect_text "$ksp" "$p" "$file" 'alias(libs.plugins.ksp)'
  done

  # Nothing in the catalog is left over, and the build files name nothing that it does not hold.
  used="$(cat "$p/build.gradle.kts" "$p/app/build.gradle.kts" | grep -o '(libs\.[A-Za-z0-9.]*)' | tr -d '()' |
    LC_ALL=C sort -u)"
  [ "$(catalog_accessors "$p/$catalog")" = "$used" ] \
    || fail "$COMBINATION: catalog and build files differ: $(diff <(catalog_accessors "$p/$catalog") <(echo "$used"))"
  used="$(sed -n 's/.*version\.ref = "\([^"]*\)".*/\1/p' "$p/$catalog" | LC_ALL=C sort -u)"
  [ "$(catalog_versions "$p/$catalog")" = "$used" ] \
    || fail "$COMBINATION: versions without a use: $(diff <(catalog_versions "$p/$catalog") <(echo "$used"))"
}

REQ_android_template_1_5_contains_the_chosen_features_only() {
  local p navigation hilt room COMBINATION
  for navigation in false true; do
    for hilt in false true; do
      for room in false true; do
        COMBINATION="navigation=$navigation hilt=$hilt room=$room"
        p="$(new_project)"
        render "$p" "navigation=$navigation" "hilt=$hilt" "room=$room" || fail "$COMBINATION: copier exited $?"
        expect_features_only "$p" "$navigation" "$hilt" "$room"
        (expect_clean_text "$p") || fail "in $COMBINATION"
      done
    done
  done
}

# ktlint wants the imports in ASCII order, which depends on the application ID.
REQ_android_template_1_6_sorts_the_imports_for_any_application_id() {
  local p id features file
  for id in aa.app org.zoo.app; do
    for features in false true; do
      p="$(new_project)"
      render "$p" "application_id=$id" "navigation=$features" "hilt=$features" "room=$features" \
        || fail "copier exited $?"
      find "$p" -name '*.kt' > "$TMP_ROOT/kotlin-files"
      [ -s "$TMP_ROOT/kotlin-files" ] || fail "$id: no Kotlin file"
      while IFS= read -r file; do
        grep '^import ' "$file" | LC_ALL=C sort -c || fail "$id: imports of $(basename "$file") are not sorted"
      done < "$TMP_ROOT/kotlin-files"
    done
  done
}

# "build" is a valid part of an application ID: only the output of the modules may be ignored.
REQ_android_template_1_6_tracks_the_sources_of_a_package_named_build() {
  isolate_git
  local p file ignored; p="$(new_project)"
  render "$p" application_id=com.build.app || fail "copier exited $?"
  git_repo "$p"
  [ -f "$p/$SOURCES/com/build/app/MainActivity.kt" ] || fail "no source file"
  (cd "$p" && find . -type f ! -path './.git/*') > "$TMP_ROOT/generated-files"
  ignored="$(git -C "$p" check-ignore --stdin < "$TMP_ROOT/generated-files")"
  [ -z "$ignored" ] || fail "git ignores generated files: $ignored"
  for file in build/x app/build/x feature/login/build/x a/b/c/build/x app/build/generated/src/main/build/X.kt \
    buildSrc/build/x .gradle/x buildSrc/.gradle/x .kotlin/x .idea/x app/app.iml local.properties .DS_Store; do
    git -C "$p" check-ignore -q "$file" || fail "git does not ignore $file"
  done
  # What signs a release. gitleaks does not see that a keystore is a secret.
  for file in upload.jks app/release.keystore keystore.properties app/keystore.properties; do
    git -C "$p" check-ignore -q "$file" || fail "git does not ignore $file"
  done
  # Spotless takes no exception to an exclusion, so this pattern would hide the sources too.
  ! grep -v '^ *//' "$p/gradle/quality.gradle.kts" | grep -qF '"**/build/**"' || fail "Spotless skips the package"
}

# From Android 12, allowBackup="false" does not stop a transfer to another device, and "root" does
# not cover the other domains.
REQ_android_template_1_6_keeps_the_data_out_of_backups_and_transfers() {
  local p section domains; p="$(new_project)"
  render "$p" || fail "copier exited $?"
  for section in cloud-backup device-transfer; do
    domains="$(sed -n "/<$section>/,/<\/$section>/s/.*<exclude domain=\"\([a-z_]*\)\" \/>.*/\1/p" \
      "$p/app/src/main/res/xml/data_extraction_rules.xml" | LC_ALL=C sort | tr '\n' ' ')"
    [ "$domains" = "database device_database device_file device_root device_sharedpref external file root sharedpref " ] \
      || fail "$section excludes: $domains"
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
  local sdk p res theme icons
  for sdk in 24 25 26 30 31; do
    p="$(new_project)"
    render "$p" "min_sdk=$sdk" || fail "copier exited $?"
    res="$p/app/src/main/res"; theme="$p/$SOURCES/com/example/myapp/ui/theme/Theme.kt"
    grep -qxF "        minSdk = $sdk" "$p/app/build.gradle.kts" || fail "$sdk: wrong minSdk"
    icons="$(cd "$res" && grep -c '<adaptive-icon' mipmap-*/* /dev/null | grep -v /dev/null | LC_ALL=C sort | tr '\n' ' ')"
    if [ "$sdk" -lt 26 ]; then # Android 7 cannot load an adaptive icon and needs another one
      [ "$icons" = "mipmap-anydpi-v26/ic_launcher.xml:1 mipmap-anydpi/ic_launcher.xml:0 " ] || fail "$sdk: icons: $icons"
    else
      [ "$icons" = "mipmap-anydpi/ic_launcher.xml:1 " ] || fail "$sdk: icons: $icons"
    fi
    [ -f "$theme" ] || fail "$sdk: no theme"
    if [ "$sdk" -lt 31 ]; then
      grep -q SDK_INT "$theme" || fail "$sdk: dynamic colours without a version check"
    else
      ! grep -q SDK_INT "$theme" || fail "$sdk: useless version check"
    fi
    (expect_clean_text "$p") || fail "with min_sdk $sdk"
  done
}

expect_no_machine() { # expect_no_machine <project>: nothing in it refers to this machine
  local p="$1" text found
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

REQ_android_template_1_7_holds_no_path_of_the_machine() {
  local p; p="$(new_project)"
  render "$p" || fail "copier exited $?"
  expect_no_machine "$p"
}

REQ_android_template_1_7_renders_without_the_git_configuration_of_the_user() {
  # The template repository is made once per script: another root makes a new one.
  local p; TMP_ROOT="$(mktemp -d "$TMP_ROOT/signing.XXXXXX")" || fail "no temporary directory"
  export GIT_CONFIG_GLOBAL="$TMP_ROOT/gitconfig"
  git config --file "$GIT_CONFIG_GLOBAL" commit.gpgsign true
  git config --file "$GIT_CONFIG_GLOBAL" gpg.program false
  git init -q "$TMP_ROOT/signed"
  ! git -C "$TMP_ROOT/signed" -c user.name=t -c user.email=t@t commit -q --allow-empty -m signed 2>/dev/null \
    || fail "this configuration does not stop a commit"
  p="$(new_project)"
  render "$p" || fail "render exited $?"
  [ -f "$p/settings.gradle.kts" ] || fail "no project was generated"
}

# Lint reads the test code that KSP generates and crashes on a file that is being rewritten. The real order
# of the tasks is checked in tests/android/defects.sh.
REQ_android_template_3_5_lint_runs_after_the_code_generation() {
  local p text code; p="$(new_project)"; render "$p" hilt=true room=true || fail "copier failed"
  code="$(grep -v '^ *//' "$p/gradle/quality.gradle.kts")"
  # The second one is the call, alone on its line, and not the function.
  for text in 'mustRunAfter(.*"ksp${component}Kotlin"' '^ *runLintAfterKsp()$'; do
    printf '%s\n' "$code" | grep -q "$text" || fail "no order between lint and KSP: no $text"
  done
}

# The template updates quality.gradle.kts but not the catalog: a plugin named in the catalog would be
# missing from it, or have another version, after an update.
REQ_android_template_4_5_quality_plugins_are_not_in_the_catalog() {
  local p file name found; p="$(new_project)"
  render "$p" navigation=true hilt=true room=true || fail "copier exited $?"
  for file in gradle/libs.versions.toml settings.gradle.kts build.gradle.kts app/build.gradle.kts; do
    [ -f "$p/$file" ] || fail "no $file"
    found="$(grep -niE 'spotless|ktlint|detekt' "$p/$file")"
    [ -z "$found" ] || fail "$file names a quality tool: $found"
  done
  for name in 'spotless-plugin-gradle:' 'ktlintVersion = "' 'detektVersion = "'; do
    grep -qE "$name[0-9]+\.[0-9]+\.[0-9]+" "$p/gradle/quality.gradle.kts" || fail "no version after $name"
  done
}

REQ_android_template_5_1_calls_the_shared_workflow() {
  local p ci; p="$(new_project)"; ci="$p/.github/workflows/ci.yml"
  render "$p" || fail "copier exited $?"
  expect_yaml "$ci" '.["true"]' '{"pull_request":{"branches":["main"]},"push":{"branches":["main"]}}'
  expect_yaml "$ci" '[.jobs[]]' \
    '[{"uses":"OlivierGuillet/sdlc-harness/.github/workflows/android-ci.yml@v1"}]'
}

REQ_android_template_5_10_requests_read_access_only() {
  local p ci; p="$(new_project)"; ci="$p/.github/workflows/ci.yml"
  render "$p" || fail "copier exited $?"
  expect_yaml "$ci" .permissions '{"contents":"read"}'
  expect_yaml "$ci" '[.jobs[] | .. | objects | select(has("permissions") or has("secrets"))]' '[]'
}

REQ_android_template_5_11_cancels_the_previous_run_of_a_pull_request() {
  local p ci; p="$(new_project)"; ci="$p/.github/workflows/ci.yml"
  render "$p" || fail "copier exited $?"
  # On main there is no pull request number: each commit has its own group, and no run is cancelled.
  yaml "$ci" -r .concurrency.group | grep -qF '${{ github.event.pull_request.number || github.sha }}' \
    || fail "group: $(yaml "$ci" .concurrency.group)"
  expect_yaml "$ci" '.concurrency["cancel-in-progress"]' true
}

# What Dependabot does with a dependency. "*" in a pattern stands for any text, as in the shell.
matches() { # matches <name> <patterns, one per line>
  local pattern
  while IFS= read -r pattern; do
    # shellcheck disable=SC2254
    case "$1" in $pattern) return 0 ;; esac
  done <<< "$2"
  return 1
}

group_of() { # group_of <dependabot.yml> <Gradle dependency>: the first group that takes it
  local group
  for group in $(yaml "$1" -r "$GRADLE_UPDATES | .groups | keys_unsorted[]"); do
    if matches "$2" "$(yaml "$1" -r --arg group "$group" "$GRADLE_UPDATES | .groups[\$group].patterns[]")"; then
      echo "$group"; return
    fi
  done
}

ignored_versions() { # ignored_versions <dependabot.yml> <ecosystem> <dependency>: "all", a range, or nothing
  local pattern versions
  yaml "$1" -r --arg ecosystem "$2" '.updates[] | select(.["package-ecosystem"] == $ecosystem) | .ignore[]
    | [.["dependency-name"], ((.versions // ["all"]) | join(" "))] | @tsv' |
    while IFS=$'\t' read -r pattern versions; do
      if matches "$3" "$pattern"; then echo "$versions"; fi
    done
}

GRADLE_UPDATES='.updates[] | select(.["package-ecosystem"] == "gradle")'

REQ_android_template_6_1_updates_gradle_and_actions_weekly() {
  local p dependabot; p="$(new_project)"; dependabot="$p/.github/dependabot.yml"
  render "$p" || fail "copier exited $?"
  expect_yaml "$dependabot" .version 2
  expect_yaml "$dependabot" \
    '[.updates[] | [.["package-ecosystem"], .directory, .schedule.interval, .["open-pull-requests-limit"]]]' \
    '[["gradle","/","weekly",5],["github-actions","/","weekly",5]]'
}

REQ_android_template_6_1_ignores_what_the_template_updates() {
  local p dependabot name; p="$(new_project)"; dependabot="$p/.github/dependabot.yml"
  render "$p" || fail "copier exited $?"
  # Hilt does not support Kotlin 2.5 yet.
  for name in org.jetbrains.kotlin.android org.jetbrains.kotlin.plugin.compose org.jetbrains.kotlin:kotlin-stdlib; do
    [ "$(ignored_versions "$dependabot" gradle "$name")" = "[2.5,)" ] \
      || fail "$name: ignored: $(ignored_versions "$dependabot" gradle "$name")"
  done
  for name in com.diffplug.spotless:spotless-plugin-gradle dev.detekt:detekt-cli; do
    [ "$(ignored_versions "$dependabot" gradle "$name")" = all ] || fail "$name is not ignored"
  done
  name=OlivierGuillet/sdlc-harness/.github/workflows/android-ci.yml
  [ "$(ignored_versions "$dependabot" github-actions "$name")" = all ] || fail "the shared workflow is not ignored"
  for name in com.android.application com.google.devtools.ksp androidx.room:room-runtime \
    org.jetbrains.kotlinx:kotlinx-serialization-core; do
    [ -z "$(ignored_versions "$dependabot" gradle "$name")" ] || fail "$name is ignored"
  done
}

REQ_android_template_6_2_groups_kotlin_ksp_and_compose() {
  local p dependabot name; p="$(new_project)"; dependabot="$p/.github/dependabot.yml"
  render "$p" || fail "copier exited $?"
  for name in org.jetbrains.kotlin.android org.jetbrains.kotlin.plugin.compose \
    org.jetbrains.kotlin.plugin.serialization com.google.devtools.ksp; do
    [ "$(group_of "$dependabot" "$name")" = kotlin ] || fail "$name is in the group: $(group_of "$dependabot" "$name")"
  done
  for name in androidx.room:room-runtime com.android.application org.jetbrains.kotlinx:kotlinx-serialization-core; do
    [ "$(group_of "$dependabot" "$name")" = libraries ] \
      || fail "$name is in the group: $(group_of "$dependabot" "$name")"
  done
  expect_yaml "$dependabot" "$GRADLE_UPDATES | .groups | map_values(.[\"update-types\"])" \
    '{"kotlin":null,"libraries":["minor","patch"]}'
}

REQ_android_template_5_8_has_one_exception_file_per_security_tool() {
  local p file; p="$(new_project)"
  render "$p" || fail "copier exited $?"
  for file in .gitleaks.toml .mobsf .semgrep-exceptions osv-scanner.toml; do
    [ -f "$p/$file" ] || fail "no $file"
    grep -qF "\`$file\`" "$p/README.md" || fail "the README does not name $file"
  done
  # The same file describes the updates. Without --defaults, Copier asks every question again.
  grep -qxF 'copier update --defaults' "$p/README.md" || fail "the README does not give: copier update --defaults"
  # Without this line, a configuration file replaces the rules of gitleaks and nothing is found.
  grep -qxF 'useDefault = true' "$p/.gitleaks.toml" || fail "gitleaks would run without its default rules"
}

xcode_project() { # xcode_project <project> <jq arguments>: queries its only project.xcproj, whose lists end with a comma
  local p="$1"; shift
  tr '\n' ' ' < "$(echo "$p"/*.xcodeproj/project.xcproj)" | sed 's/,\([[:space:]]*[]}]\)/\1/g' | jq -c "$@"
}

expect_xcode() { # expect_xcode <project> <jq filter> <expected compact JSON>
  local value; value="$(xcode_project "$1" "$2")" || fail "cannot read the Xcode project"
  [ "$value" = "$3" ] || fail "$2 is $value"
}

answered() { # answered <project>: the questions of its answers file, in alphabetical order
  yaml "$1/.copier-answers.yml" -r '[keys[] | select(startswith("_") | not)] | join(" ")'
}

REQ_ios_template_1_1_asks_the_questions_of_the_platform() {
  local p out template; p="$(new_project)"
  expect_yaml "$REPO/copier.yml" '.platform | [.choices, has("default")]' '[["android","ios"],false]'
  expect_refused platform=windows
  template="$(template_repository)" || fail "no template"
  if out="$(isolated_copier copy --defaults --quiet --vcs-ref HEAD --data project_name="My App" \
    --data application_id=com.example.myapp --data bundle_id=com.example.myapp "$template" "$p" 2>&1)"; then
    fail "Copier chose a platform"
  fi
  printf '%s' "$out" | grep -qF '"platform" is required' || fail "another error: $out"
  [ -z "$(ls -A "$p")" ] || fail "files were generated: $(ls -A "$p")"

  [ "$(questions ios | tr '\n' ' ')" = "platform project_name bundle_id min_ios navigation swiftdata sonar " ] \
    || fail "questions: $(questions ios)"
  render "$p" || fail "copier exited $?"
  [ "$(answered "$p")" = "application_id hilt min_sdk navigation platform project_name room sonar" ] \
    || fail "answers for Android: $(answered "$p")"
  p="$(new_project)"; render_ios "$p" || fail "copier exited $?"
  [ "$(answered "$p")" = "bundle_id min_ios navigation platform project_name sonar swiftdata" ] \
    || fail "answers for iOS: $(answered "$p")"
}

REQ_ios_template_1_2_asks_the_five_questions() {
  local p answers='[.project_name, .bundle_id, .min_ios, .navigation, .swiftdata]'; p="$(new_project)"
  render_ios "$p" "project_name=Other App" bundle_id=com.example.other min_ios=26.1 navigation=true swiftdata=true ||
    fail "copier exited $?"
  expect_yaml "$p/.copier-answers.yml" "$answers" '["Other App","com.example.other","26.1",true,true]'
  p="$(new_project)"; render_ios "$p" || fail "copier exited $?"
  expect_yaml "$p/.copier-answers.yml" "$answers" '["My App","com.example.myapp","18.0",false,false]'
}

REQ_ios_template_1_3_refuses_an_invalid_bundle_identifier() {
  local id p
  for id in myapp com..x com.example. com.1app com.my_app com.app- 'com.ex ample'; do
    expect_refused "bundle_id=$id" platform=ios
  done
  for id in com.example.my-app com.Example.App; do
    p="$(new_project)"; render_ios "$p" "bundle_id=$id" || fail "$id was refused"
    expect_xcode "$p" '.targets[0]["build-settings"].PRODUCT_BUNDLE_IDENTIFIER' "\"$id\""
  done
}

REQ_ios_template_1_3_refuses_a_minimum_version_out_of_range() {
  local version p target='.["build-settings"].IPHONEOS_DEPLOYMENT_TARGET'
  for version in 17.0 19.0 25.4 28.0 18 latest; do expect_refused "min_ios=$version" platform=ios; done
  for version in 18.0 18.6 26.0 27.2; do
    p="$(new_project)"; render_ios "$p" "min_ios=$version" || fail "$version was refused"
    expect_xcode "$p" "$target" "\"$version\""
  done
  p="$(new_project)"; render_ios "$p" || fail "copier exited $?"
  expect_xcode "$p" "$target" '"18.0"'
}

REQ_ios_template_1_4_uses_the_name_and_the_identifier() {
  local p scheme name="Été 2-b"; p="$(new_project)"
  render_ios "$p" "project_name=$name" bundle_id=com.example.other min_ios=26.1 || fail "copier exited $?"
  [ -f "$p/$name.xcodeproj/project.xcproj" ] || fail "no project named $name: $(ls "$p")"
  expect_xcode "$p" '[.targets[] | [.name, .product, .dependencies]]' \
    "[[\"$name\",\"Products/$name.app\",null],[\"${name}Tests\",\"Products/${name}Tests.xctest\",[\"$name\"]]]"
  expect_xcode "$p" '[.targets[]["build-settings"] | [.INFOPLIST_KEY_CFBundleDisplayName, .PRODUCT_BUNDLE_IDENTIFIER]]' \
    "[[\"$name\",\"com.example.other\"],[null,\"com.example.other.tests\"]]"
  expect_xcode "$p" '.targets[1]["build-settings"].TEST_HOST' "\"\$(BUILT_PRODUCTS_DIR)/$name.app/$name\""
  expect_xcode "$p" '[.. | objects | .IPHONEOS_DEPLOYMENT_TARGET // empty]' '["26.1"]'
  scheme="$p/$name.xcodeproj/xcshareddata/xcschemes/$name.xcscheme"
  [ -f "$scheme" ] || fail "no scheme named $name"
  # The scheme finds a target by its identifier.
  [ "$(grep -o 'BlueprintIdentifier = "[^"]*"' "$scheme" | sort -u | grep -o '[0-9A-F]\{24\}')" = \
    "$(xcode_project "$p" -r '.targets[].id')" ] || fail "the scheme and the project have other targets"
  [ "$(grep -o 'BuildableName = "[^"]*"' "$scheme" | sort -u)" = "BuildableName = \"$name.app\"
BuildableName = \"${name}Tests.xctest\"" ] || fail "the scheme builds: $(grep BuildableName "$scheme")"
  [ "$(grep -o 'ReferencedContainer = "[^"]*"' "$scheme" | sort -u)" = \
    "ReferencedContainer = \"container:$name.xcodeproj\"" ] || fail "the scheme names another project"
}

expect_ios_features_only() { # expect_ios_features_only <project> <navigation> <swiftdata>
  local p="$1" navigation="$2" swiftdata="$3" file key texts=homeGreeting
  local catalog="$p/App/Resources/Localizable.xcstrings"

  for file in Destination NavigationState MainTabView HomeDetailView; do
    expect_file "$navigation" "$p" "App/Navigation/$file.swift"
  done
  expect_file "$navigation" "$p" AppTests/NavigationTests.swift
  "$navigation" || [ ! -e "$p/App/Navigation" ] || fail "$COMBINATION: unexpected App/Navigation"
  expect_text "$navigation" "$p" App/RootView.swift 'MainTabView()'

  for file in App/Storage/Item.swift App/Storage/ItemStore.swift AppTests/ItemStoreTests.swift; do
    expect_file "$swiftdata" "$p" "$file"
  done
  "$swiftdata" || [ ! -e "$p/App/Storage" ] || fail "$COMBINATION: unexpected App/Storage"
  expect_text "$swiftdata" "$p" App/MainApp.swift 'import SwiftData'
  expect_text "$swiftdata" "$p" App/MainApp.swift '.environment(\.itemStore, '
  expect_text "$swiftdata" "$p" README.md '## Changing the stored data'

  if "$navigation"; then
    texts="favoritesMessage favoritesTitle homeDetailLink homeDetailMessage homeDetailTitle homeGreeting homeTitle"
    texts="$texts profileMessage profileTitle"
  fi
  [ "$(jq -r '.strings | keys | join(" ")' "$catalog")" = "$texts" ] \
    || fail "$COMBINATION: texts: $(jq -c '.strings | keys' "$catalog")"
  for key in $texts; do
    grep -rqE --include='*.swift' "[( ]\.$key([^A-Za-z]|\$)" "$p/App" || fail "$COMBINATION: no Swift file uses the text $key"
  done
  ! grep -rnE --include='*.swift' 'Text\((verbatim:|")' "$p/App" || fail "$COMBINATION: a text is not in the catalog"
}

REQ_ios_template_1_5_contains_the_chosen_features_only() {
  local p navigation swiftdata COMBINATION
  for navigation in false true; do
    for swiftdata in false true; do
      COMBINATION="navigation=$navigation swiftdata=$swiftdata"
      p="$(new_project)"
      render_ios "$p" "navigation=$navigation" "swiftdata=$swiftdata" || fail "$COMBINATION: copier exited $?"
      expect_ios_features_only "$p" "$navigation" "$swiftdata"
      (expect_clean_text "$p") || fail "in $COMBINATION"
    done
  done
}

REQ_ios_template_1_7_holds_no_path_nor_team() {
  local p; p="$(new_project)"
  render_ios "$p" || fail "copier exited $?"
  expect_no_machine "$p"
  ! grep -rqF DEVELOPMENT_TEAM "$p" || fail "a file names a development team"
}

REQ_ios_template_1_7_ignores_signing_files_and_archives() {
  local p file; p="$(new_project)"
  render_ios "$p" || fail "copier exited $?"
  isolate_git; git init -q "$p"
  for file in AuthKey_1.p8 certificate.p12 App.mobileprovision "My App.ipa" "My App.xcarchive/Info.plist"; do
    git -C "$p" check-ignore -q "keys/$file" || fail "git does not ignore $file"
  done
}

# The files of such a folder join its target without being listed.
REQ_ios_template_1_9_uses_synchronized_folders() {
  local p; p="$(new_project)"
  render_ios "$p" || fail "copier exited $?"
  expect_xcode "$p" '[.files[] | select(.path) | [.kind, .path, .["target-membership"]]]' \
    '[["folder","App",["My App"]],["folder","AppTests",["My AppTests"]]]'
  ls "$p"/App/*.swift "$p"/AppTests/*.swift > /dev/null || fail "a folder has no Swift file"
  ! grep -qF .swift "$p/My App.xcodeproj/project.xcproj" || fail "the project lists a Swift file"
}

REQ_ios_template_1_10_leaves_android_projects_alone() {
  local p found; p="$(new_project)"
  render "$p" navigation=true hilt=true room=true || fail "copier exited $?"
  [ -f "$p/settings.gradle.kts" ] || fail "no project was generated"
  found="$(find "$p" -name '*.swift' -o -name '*.xcodeproj' -o -name .swiftlint.yml -o -name .swift-format)"
  [ -z "$found" ] || fail "iOS files: $found"
  expect_yaml "$p/.copier-answers.yml" '[keys[] | select(. == "bundle_id" or . == "min_ios" or . == "swiftdata")]' '[]'
}

REQ_ios_template_2_7_uses_swift_6_and_no_package() {
  local p; p="$(new_project)"
  render_ios "$p" || fail "copier exited $?"
  # At the level of the project, for both targets.
  expect_xcode "$p" '[.. | objects | .SWIFT_VERSION // empty]' '["6.0"]'
  expect_xcode "$p" '[.. | objects | .SWIFT_TREAT_WARNINGS_AS_ERRORS // empty]' '["YES"]'
  expect_xcode "$p" '.["build-settings"] | [.SWIFT_VERSION, .SWIFT_TREAT_WARNINGS_AS_ERRORS]' '["6.0","YES"]'
  ! grep -qi package "$p/My App.xcodeproj/project.xcproj" || fail "the project names a package"
  [ -z "$(find "$p" -name 'Package.*')" ] || fail "there is a package file"
}

REQ_ios_template_2_8_supports_iphone_and_ipad() {
  local p; p="$(new_project)"
  render_ios "$p" || fail "copier exited $?"
  expect_xcode "$p" '[.. | objects | .TARGETED_DEVICE_FAMILY // empty]' '["1,2"]'
}

REQ_ios_template_5_1_calls_the_shared_workflow() {
  local p ci; p="$(new_project)"; ci="$p/.github/workflows/ci.yml"
  render_ios "$p" || fail "copier exited $?"
  expect_yaml "$ci" '.["true"]' '{"pull_request":{"branches":["main"]},"push":{"branches":["main"]}}'
  expect_yaml "$ci" '[.jobs[]]' \
    '[{"uses":"OlivierGuillet/sdlc-harness/.github/workflows/ios-quality.yml@v1"}]'
}

REQ_ios_template_5_11_requests_read_access_only() {
  local p ci; p="$(new_project)"; ci="$p/.github/workflows/ci.yml"
  render_ios "$p" || fail "copier exited $?"
  expect_yaml "$ci" .permissions '{"contents":"read"}'
  expect_yaml "$ci" '[.jobs[] | .. | objects | select(has("permissions") or has("secrets"))]' '[]'
}

REQ_ios_template_5_12_cancels_the_previous_run_of_a_pull_request() {
  local p android; p="$(new_project)"
  render_ios "$p" || fail "copier exited $?"
  # The same group as an Android project: on main, each commit has its own, and no run is cancelled.
  expect_yaml "$p/.github/workflows/ci.yml" .concurrency \
    '{"group":"ci-${{ github.event.pull_request.number || github.sha }}","cancel-in-progress":true}'
  android="$(new_project)"; render "$android" || fail "copier exited $?"
  expect_yaml "$android/.github/workflows/ci.yml" .concurrency "$(yaml "$p/.github/workflows/ci.yml" .concurrency)"
}

# While a project has no package, the run of Dependabot for Swift fails, so its entry waits as comments.
REQ_ios_template_6_1_updates_the_actions_weekly_and_packages_when_enabled() {
  local p dependabot name actions; p="$(new_project)"; dependabot="$p/.github/dependabot.yml"
  render_ios "$p" || fail "copier exited $?"
  actions='{"package-ecosystem":"github-actions","directory":"/","schedule":{"interval":"weekly"},"open-pull-requests-limit":5'
  actions="$actions"',"ignore":[{"dependency-name":"OlivierGuillet/sdlc-harness*"}]}'
  expect_yaml "$dependabot" . "{\"version\":2,\"updates\":[$actions]}"
  name=OlivierGuillet/sdlc-harness/.github/workflows/ios-quality.yml
  [ "$(ignored_versions "$dependabot" github-actions "$name")" = all ] || fail "the shared workflow is not ignored"

  grep '^ *# ' "$dependabot" | grep -qi 'first package' || fail "the file does not say when to enable the entry"
  # The block goes from the entry to the next empty line.
  awk '/^ *# - package-ecosystem: swift$/ { block = 1 } /^$/ { block = 0 } block { sub(/# /, "") } { print }' \
    "$dependabot" > "$TMP_ROOT/enabled.yml"
  expect_yaml "$TMP_ROOT/enabled.yml" . '{"version":2,"updates":[{"package-ecosystem":"swift","directory":"/",'\
'"schedule":{"interval":"weekly"},"open-pull-requests-limit":5},'"$actions]}"
  readme_says "$p" 'Swift packages' 'first' '.github/dependabot.yml' '`# `'
}

readme_says() { # readme_says <project> <title> <text> ...: this section of its README holds each text
  local p="$1" title="$2" section text; shift 2
  section="$(awk -v title="## $title" '/^## / { inside = ($0 == title) } inside' "$p/README.md")"
  [ -n "$section" ] || fail "the README has no section: $title"
  for text in "$@"; do
    printf '%s' "$section" | grep -qF -e "$text" || fail "README, $title: does not say: $text"
  done
}

# An application that cannot open its store stops at its start, and no check sees it.
REQ_ios_template_2_6_explains_how_to_change_the_stored_data() {
  local p; p="$(new_project)"
  render_ios "$p" swiftdata=true || fail "copier exited $?"
  readme_says "$p" 'Changing the stored data' 'default value' VersionedSchema SchemaMigrationPlan originalName \
    'stops at its start' 'scripts/check.sh' App/MainApp.swift 'published version'
}

REQ_ios_template_5_9_has_one_exception_file_per_security_tool() {
  local p file; p="$(new_project)"
  render_ios "$p" || fail "copier exited $?"
  for file in .gitleaks.toml .mobsf .semgrep-exceptions osv-scanner.toml; do
    [ -f "$p/$file" ] || fail "no $file"
    grep -qF "\`$file\`" "$p/README.md" || fail "the README does not name $file"
  done
  # Without this line, a configuration file replaces the rules of gitleaks and nothing is found.
  grep -qxF 'useDefault = true' "$p/.gitleaks.toml" || fail "gitleaks would run without its default rules"
}

render_with_sonar() { # render_with_sonar <platform>: prints a project of this platform that sends its analysis
  local p choice=server; p="$(new_project)"
  [ "$1" = android ] || choice=cloud
  render "$p" "platform=$1" "sonar=$choice" && [ -f "$p/sonar-project.properties" ] && printf '%s' "$p"
}

REQ_sonar_1_1_offers_the_destination_of_the_platform() {
  local answer p
  for answer in "android server" "android none" "ios cloud" "ios none"; do
    p="$(new_project)"
    render "$p" "platform=${answer% *}" "sonar=${answer#* }" || fail "$answer was refused"
    expect_yaml "$p/.copier-answers.yml" .sonar "\"${answer#* }\""
  done
  expect_refused sonar=cloud platform=android
  expect_refused sonar=server platform=ios
}

REQ_sonar_1_2_keeps_sonar_off_by_default() {
  local platform p
  for platform in android ios; do
    p="$(new_project)"; render "$p" "platform=$platform" || fail "copier exited $?"
    expect_yaml "$p/.copier-answers.yml" .sonar '"none"'
    [ ! -e "$p/sonar-project.properties" ] || fail "$platform: unexpected settings of Sonar"
    ! grep -rqi sonar "$p/.github" || fail "$platform: the CI names Sonar"
  done
}

REQ_sonar_1_4_names_no_server_and_no_organization() {
  local platform p found
  for platform in android ios; do
    p="$(render_with_sonar "$platform")" || fail "$platform: no project with Sonar"
    # In the comments too: the values of an example would be taken for real ones.
    found="$(grep -rnE 'sonar\.(host\.url|organization|token|projectKey)[[:space:]]*[=:]' "$p")"
    [ -z "$found" ] || fail "$platform: $found"
  done
}

REQ_sonar_1_5_documents_the_settings() {
  local platform p comment text
  for platform in android ios; do
    p="$(render_with_sonar "$platform")" || fail "$platform: no project with Sonar"
    (expect_clean_text "$p") || fail "$platform"
    comment="$(grep '^#' "$p/sonar-project.properties")"
    for text in 'copier update' sonar.exclusions sonar.coverage.exclusions '--data sonar=none'; do
      printf '%s' "$comment" | grep -qF -e "$text" || fail "$platform: the comment does not name: $text"
    done
    grep -qxF 'sonar.sourceEncoding=UTF-8' "$p/sonar-project.properties" || fail "$platform: no encoding"
  done
}

# tests/template-update.test.sh checks that the README of a project without Sonar does not change.
REQ_sonar_1_5_explains_sonar_in_the_readme() {
  local p
  p="$(render_with_sonar android)" || fail "android: no project with Sonar"
  readme_says "$p" Sonar 'SonarQube server' 'commit on `main`' 'pull request' 'never blocks' sonar-project.properties \
    sonar.exclusions sonar.coverage.exclusions detekt 'scripts/check.sh coverage'
  p="$(render_with_sonar ios)" || fail "ios: no project with Sonar"
  readme_says "$p" Sonar 'SonarQube Cloud' 'commit on `main`' 'pull request' 'never blocks' sonar-project.properties \
    sonar.exclusions sonar.coverage.exclusions scripts/store-coverage.sh 'no Mac'
}

# The list is in the README of this repository.
REQ_sonar_1_5_says_what_the_ci_ignores() {
  local platform p text comment
  for platform in android ios; do
    p="$(render_with_sonar "$platform")" || fail "$platform: no project with Sonar"
    comment="$(grep '^#' "$p/sonar-project.properties")"
    for text in 'where the analysis goes' sonar.modules '${' 'README of sdlc-harness'; do
      printf '%s' "$comment" | grep -qF -e "$text" || fail "$platform: the comment does not say: $text"
    done
  done
}

# The token only goes to the shared workflow. The values are the settings of the repository in GitHub.
REQ_sonar_2_1_hands_the_connection_to_the_shared_workflow() {
  local platform p without job
  for platform in android ios; do
    p="$(render_with_sonar "$platform")" || fail "$platform: no project with Sonar"
    if [ "$platform" = android ]; then
      job='{"uses":"OlivierGuillet/sdlc-harness/.github/workflows/android-ci.yml@v1",'\
'"with":{"sonar-project-key":"${{ vars.SONAR_PROJECT_KEY }}"},'\
'"secrets":{"SONAR_TOKEN":"${{ secrets.SONAR_TOKEN }}","SONAR_HOST_URL":"${{ secrets.SONAR_HOST_URL }}"}}'
    else
      job='{"uses":"OlivierGuillet/sdlc-harness/.github/workflows/ios-quality.yml@v1",'\
'"with":{"sonar-project-key":"${{ vars.SONAR_PROJECT_KEY }}","sonar-organization":"${{ vars.SONAR_ORGANIZATION }}"},'\
'"secrets":{"SONAR_TOKEN":"${{ secrets.SONAR_TOKEN }}"}}'
    fi
    expect_yaml "$p/.github/workflows/ci.yml" '[.jobs[]]' "[$job]"
    # Nothing else differs, such as the permissions and the events.
    without="$(new_project)"; render "$without" "platform=$platform" || fail "copier exited $?"
    expect_yaml "$p/.github/workflows/ci.yml" 'del(.jobs)' "$(yaml "$without/.github/workflows/ci.yml" 'del(.jobs)')"
  done
}

REQ_sonar_4_6_separates_tests_from_sources() {
  local platform p sources tests file generated
  for platform in android ios; do
    p="$(render_with_sonar "$platform")" || fail "$platform: no project with Sonar"
    sources="$(sed -n 's/^sonar\.sources=//p' "$p/sonar-project.properties")"
    tests="$(sed -n 's/^sonar\.tests=//p' "$p/sonar-project.properties")"
    [ -n "$sources" ] && [ -d "$p/$sources" ] || fail "$platform: no directory of sources: $sources"
    [ -n "$tests" ] && [ -d "$p/$tests" ] || fail "$platform: no directory of tests: $tests"
    # Each file of code is in one of them, and in one only.
    (cd "$p" && find . \( -name '*.kt' -o -name '*.swift' \)) | sed 's|^\./||' > "$TMP_ROOT/code"
    [ -s "$TMP_ROOT/code" ] || fail "$platform: no code"
    while IFS= read -r file; do
      case "$file" in
        *Test.kt | *Tests.swift) is_only_in "$file" "$tests" "$sources" ;;
        *) is_only_in "$file" "$sources" "$tests" ;;
      esac || fail "$platform: $file is not in the right directory"
    done < "$TMP_ROOT/code"
    for generated in .gradle build app/build .build DerivedData; do
      ! is_in "$generated" "$sources" && ! is_in "$generated" "$tests" || fail "$platform: $generated would be analysed"
    done
  done
}
is_in() { [ "$2" = . ] || case "$1/" in "$2"/*) ;; *) return 1 ;; esac; } # is_in <path> <directory>
is_only_in() { is_in "$1" "$2" && ! is_in "$1" "$3"; }

run_case REQ_android_template_1_1_asks_for_the_eight_questions
run_case REQ_android_template_1_3_refuses_an_invalid_application_id
run_case REQ_android_template_1_3_refuses_a_minimum_sdk_out_of_range
run_case REQ_android_template_1_3_refuses_a_project_name_with_other_characters
run_case REQ_android_template_1_4_uses_the_application_id_and_the_name
run_case REQ_android_template_1_5_contains_the_chosen_features_only
run_case REQ_android_template_1_6_sorts_the_imports_for_any_application_id
run_case REQ_android_template_1_6_tracks_the_sources_of_a_package_named_build
run_case REQ_android_template_1_6_keeps_the_data_out_of_backups_and_transfers
run_case REQ_android_template_1_6_lets_lint_accept_any_project_name
run_case REQ_android_template_1_6_fits_the_minimum_sdk
run_case REQ_android_template_1_7_holds_no_path_of_the_machine
run_case REQ_android_template_1_7_renders_without_the_git_configuration_of_the_user
run_case REQ_android_template_3_5_lint_runs_after_the_code_generation
run_case REQ_android_template_4_5_quality_plugins_are_not_in_the_catalog
run_case REQ_android_template_5_1_calls_the_shared_workflow
run_case REQ_android_template_5_8_has_one_exception_file_per_security_tool
run_case REQ_android_template_5_10_requests_read_access_only
run_case REQ_android_template_5_11_cancels_the_previous_run_of_a_pull_request
run_case REQ_android_template_6_1_updates_gradle_and_actions_weekly
run_case REQ_android_template_6_1_ignores_what_the_template_updates
run_case REQ_android_template_6_2_groups_kotlin_ksp_and_compose
run_case REQ_ios_template_1_1_asks_the_questions_of_the_platform
run_case REQ_ios_template_1_2_asks_the_five_questions
run_case REQ_ios_template_1_3_refuses_an_invalid_bundle_identifier
run_case REQ_ios_template_1_3_refuses_a_minimum_version_out_of_range
run_case REQ_ios_template_1_4_uses_the_name_and_the_identifier
run_case REQ_ios_template_1_5_contains_the_chosen_features_only
run_case REQ_ios_template_1_7_holds_no_path_nor_team
run_case REQ_ios_template_1_7_ignores_signing_files_and_archives
run_case REQ_ios_template_1_9_uses_synchronized_folders
run_case REQ_ios_template_1_10_leaves_android_projects_alone
run_case REQ_ios_template_2_6_explains_how_to_change_the_stored_data
run_case REQ_ios_template_2_7_uses_swift_6_and_no_package
run_case REQ_ios_template_2_8_supports_iphone_and_ipad
run_case REQ_ios_template_5_1_calls_the_shared_workflow
run_case REQ_ios_template_5_11_requests_read_access_only
run_case REQ_ios_template_5_12_cancels_the_previous_run_of_a_pull_request
run_case REQ_ios_template_6_1_updates_the_actions_weekly_and_packages_when_enabled
run_case REQ_ios_template_5_9_has_one_exception_file_per_security_tool
run_case REQ_sonar_1_1_offers_the_destination_of_the_platform
run_case REQ_sonar_1_2_keeps_sonar_off_by_default
run_case REQ_sonar_1_4_names_no_server_and_no_organization
run_case REQ_sonar_1_5_documents_the_settings
run_case REQ_sonar_1_5_explains_sonar_in_the_readme
run_case REQ_sonar_1_5_says_what_the_ci_ignores
run_case REQ_sonar_2_1_hands_the_connection_to_the_shared_workflow
run_case REQ_sonar_4_6_separates_tests_from_sources
finish
