#!/usr/bin/env bash
# Plants one defect at a time in a generated project that has the three features, and checks that the
# right tool refuses it and says where it is. A few changes that must be accepted are tried too:
#
#   tests/android/defects.sh
#
# It needs Copier, a JDK 21, the Android SDK, what ci/install-security-tools.sh needs, and access to the
# Semgrep rules and to the vulnerability database.
#
# At the end, it stops the Gradle daemons, also those of other projects with the same Gradle version and
# Gradle user home. Never run two scripts of this directory at once with the same Gradle user home.
. "$(dirname "$0")/../lib.sh"
need_copier
isolate_git

PROJECT="$TMP_ROOT/my project"
LOG="$TMP_ROOT/output.log" # what the current command wrote
SOURCES=app/src/main/kotlin/com/example/myapp
CATALOG=gradle/libs.versions.toml
# Assembled here, because a secret scanner must not find it in this repository. It has the form of a
# GitHub token.
SECRET_START="$(printf '%s%s' gh p_)"
SECRET_END="$(printf '%s%s' q8Zr3LmX7cVb2NtY5w Kd9PsF4hJa6GeU1oTi)"

try() { # try <function>: runs the case, then restores the project
  run_case "$1"
  git -C "$PROJECT" reset -q --hard "$FRESH" && git -C "$PROJECT" clean -fdq && return
  echo "FAIL $(basename "$0"): the project could not be restored after $1"
  exit 1
}

edit() { # edit <file> <sed expression>: fails when it changes nothing
  sed "$2" "$1" > "$TMP_ROOT/edited" || fail "cannot edit $1"
  ! cmp -s "$1" "$TMP_ROOT/edited" || fail "the defect was not planted in $1"
  cat "$TMP_ROOT/edited" > "$1"
}

changed_files() { git status --porcelain | sed 's/^...//'; }

check() { # check <argument>...: runs the check script, with its status in STATUS and its output in LOG
  STATUS=0
  scripts/check.sh "$@" > "$LOG" 2>&1 || STATUS=$?
}

expect_accepted() { [ "$STATUS" = 0 ] || fail_with_log "refused, with status $STATUS" "$LOG"; }

expect_refused() { [ "$STATUS" != 0 ] || fail_with_log "accepted" "$LOG"; }

expect_named() { # expect_named <text>...: one line of the output holds all of them
  local text lines; lines="$(cat "$LOG")"
  for text in "$@"; do
    lines="$(printf '%s\n' "$lines" | grep -F -e "$text")" || fail_with_log "no line with: $*" "$LOG"
  done
}

check_security() { # check_security: runs the security tools on the last commit
  STATUS=0
  # Semgrep writes in the home directory.
  HOME="$TMP_ROOT/home" PATH="$TMP_ROOT/security tools/bin:$PATH" GITHUB_STEP_SUMMARY="$TMP_ROOT/summary.md" \
    "$REPO/ci/android-security.sh" . > "$LOG" 2>&1 || STATUS=$?
  cat "$TMP_ROOT/summary.md" >> "$LOG" # the same lines, plus what only the summary would hold
  : > "$TMP_ROOT/summary.md"
}

expect_reported() { # expect_reported <tool> <text>...: the tool refused the project, in a line with all the texts
  local tool="$1"; shift
  [ "$STATUS" = 1 ] || fail_with_log "status $STATUS instead of 1" "$LOG"
  ! grep -q 'could not run' "$LOG" || fail_with_log "a tool could not run" "$LOG"
  awk -v title="### $tool" '/^##/ { inside = ($0 == title) } inside' "$LOG" > "$TMP_ROOT/section"
  mv "$TMP_ROOT/section" "$LOG"
  expect_named "$@"
}

REQ_android_template_3_1_formats_only_the_given_file() {
  edit "$SOURCES/MainActivity.kt" 's/^    /  /'
  edit app/build.gradle.kts 's/ = /=/'
  check format "$SOURCES/MainActivity.kt"
  expect_accepted
  [ "$(changed_files)" = app/build.gradle.kts ] || fail "different from the last commit: $(changed_files)"
}

REQ_android_template_3_3_formats_every_file() {
  edit "$SOURCES/MainActivity.kt" 's/^    /  /'
  edit app/build.gradle.kts 's/ = /=/'
  check format
  expect_accepted
  [ -z "$(changed_files)" ] || fail "different from the last commit: $(changed_files)"
}

REQ_android_template_3_4_names_a_file_that_does_not_parse() {
  printf 'package com.example.myapp\n\nfun broken( {\n' > "$SOURCES/Broken.kt"
  check format "$SOURCES/Broken.kt"
  expect_refused
  expect_named "the formatting failed for:" "$SOURCES/Broken.kt"
  expect_named "3:12 Expecting ')'" # the reason, given by ktlint
}

REQ_android_template_3_5_fast_refuses_a_badly_formatted_file() {
  edit "$SOURCES/MainActivity.kt" 's/^    /  /'
  check fast
  expect_refused
  expect_named "format violations"
  expect_named "$SOURCES/MainActivity.kt"
}

REQ_android_template_3_5_fast_refuses_a_failing_test() {
  cat > app/src/test/kotlin/com/example/myapp/DefectTest.kt <<'KOTLIN'
package com.example.myapp

import org.junit.Assert.assertEquals
import org.junit.Test

class DefectTest {
    @Test
    fun `one is two`() = assertEquals(2, 1)
}
KOTLIN
  check fast
  expect_refused
  expect_named "DefectTest" "one is two" "FAILED"
}

# Not a defect: without this order, lint crashed on generated code that KSP was writing again, in 11 of 17
# runs in a new Gradle daemon and in 5 of 54 in a daemon already used.
REQ_android_template_3_5_lint_waits_for_the_generated_test_code() {
  STATUS=0
  ./gradlew --console=plain --dry-run :app:lintAnalyzeDebugUnitTest :app:kspDebugUnitTestKotlin \
    > "$LOG" 2>&1 < /dev/null || STATUS=$?
  expect_accepted
  grep -oE '^:app:(lintAnalyze|ksp)DebugUnitTest' "$LOG" > "$TMP_ROOT/order"
  [ "$(tr '\n' ' ' < "$TMP_ROOT/order")" = ":app:kspDebugUnitTest :app:lintAnalyzeDebugUnitTest " ] ||
    fail_with_log "wrong order" "$LOG"
}

REQ_android_template_3_6_fast_refuses_a_lint_warning() {
  edit app/src/main/res/values/strings.xml 's|^</resources>|    <string name="defect">Unused</string>\
&|'
  check fast
  expect_refused
  expect_named "R.string.defect" "UnusedResources"
}

REQ_android_template_3_6_fast_accepts_an_older_library() {
  edit "$CATALOG" 's/^coreKtx = .*/coreKtx = "1.17.0"/'
  check fast
  expect_accepted
}

REQ_android_template_3_9_full_only_warns_about_a_detekt_finding() {
  cat > "$SOURCES/Defect.kt" <<'KOTLIN'
package com.example.myapp

fun lengthOf(text: String?): Int = text!!.length
KOTLIN
  check full
  expect_accepted
  expect_named "Defect.kt" "UnsafeCallOnNullableType"
  expect_named "warning:" "detekt reported problems"
}

REQ_android_template_4_5_finds_the_quality_plugins_with_other_library_versions() {
  local version
  for version in agp=9.5.2 kotlin=2.4.20 hilt=2.60.1 room=2.8.4 coreKtx=1.17.0 robolectric=4.16; do
    edit "$CATALOG" "s/^${version%%=*} = \".*/${version%%=*} = \"${version#*=}\"/"
  done
  STATUS=0
  ./gradlew --console=plain help > "$LOG" 2>&1 < /dev/null || STATUS=$?
  expect_accepted
}

# start_repositories <directory> <status>: a local server, until the end of the case. It serves the files of
# <directory>/files, answers with the status when there is no such file, writes the path of each request in
# <directory>/requests, and its own address in <directory>/address.
start_repositories() {
  python3 - "$@" > /dev/null 2>&1 <<'PYTHON' &
import http.server, os, sys
directory, missing = sys.argv[1], int(sys.argv[2])
class Repositories(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        with open(directory + "/requests", "a") as requests:
            print(self.path, file=requests)
        try:
            with open(directory + "/files" + self.path, "rb") as file:
                status, content = 200, file.read()
        except OSError:
            status, content = missing, b""
        self.send_response(status)
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        if self.command == "GET":
            self.wfile.write(content)
    do_HEAD = do_GET
server = http.server.HTTPServer(("127.0.0.1", 0), Repositories)
with open(directory + "/address.new", "w") as address:
    print("http://127.0.0.1:%d" % server.server_port, file=address)
os.rename(directory + "/address.new", directory + "/address")
server.serve_forever()
PYTHON
  # shellcheck disable=SC2064
  trap "kill $!" EXIT
  for _ in 1 2 3 4 5 6 7 8 9 10; do [ -f "$1/address" ] || sleep 1; done
  [ -f "$1/address" ] || fail "the repositories did not start"
}

# The workflows make Gradle try each file 8 times, over 2 minutes. Gradle does not document this setting: a
# version that renames it would give up after 3 tries, without a word.
REQ_android_template_5_2_tries_again_when_a_repository_refuses() {
  local directory="$TMP_ROOT/refused" options
  options="$(yaml "$REPO/.github/workflows/android-ci.yml" -r '.env.GRADLE_OPTS // ""')" || fail "cannot read the workflow"
  mkdir "$directory"
  start_repositories "$directory" 429
  : > "$directory/settings.gradle.kts"
  cat > "$directory/build.gradle.kts" <<KOTLIN
repositories { maven("$(cat "$directory/address")") { isAllowInsecureProtocol = true } }
val refused = configurations.create("refused")
dependencies { refused("com.example:library:1") }
KOTLIN
  # The first wait lasts 1 ms instead of 1 s.
  GRADLE_OPTS="$options -Dorg.gradle.internal.repository.initial.backoff=1" ./gradlew --console=plain \
    -p "$directory" dependencies --configuration refused > "$LOG" 2>&1 < /dev/null ||
    fail_with_log "Gradle could not run" "$LOG"
  [ "$(grep -c . "$directory/requests")" = 8 ] ||
    fail_with_log "not 8 tries: $(cat "$directory/requests")" "$LOG"
}

publish() { # publish <repository> <group:name:version>: adds a library to a directory of the local server
  local group name version directory
  IFS=: read -r group name version <<< "$2"
  directory="$1/$(printf '%s' "$group" | tr . /)/$name/$version"
  mkdir -p "$directory"
  printf '<project><modelVersion>4.0.0</modelVersion><groupId>%s</groupId><artifactId>%s</artifactId><version>%s</version></project>' \
    "$group" "$name" "$version" > "$directory/$name-$version.pom"
  echo "$2" > "$directory/$name-$version.jar"
}

# expect_requests <directory> <repository> <library>...: the libraries whose files were asked to the repository
expect_requests() {
  local directory="$1" repository="$2" found; shift 2
  found="$(sed -n "s|^/$repository/\(.*\)/[^/]*/[^/]*\$|\1|p" "$directory/requests" | LC_ALL=C sort -u)"
  [ "$found" = "$(printf '%s\n' "$@")" ] || fail_with_log "the libraries asked to $repository are not $*: $(cat "$directory/requests")" "$LOG"
}

# A local server plays the mirror and Maven Central. The workflow puts the script in the Gradle user home, and
# only its address is changed here.
REQ_android_template_5_13_takes_robolectric_from_the_mirror_first() {
  local directory="$TMP_ROOT/mirror" address repositories mode step
  local home="$directory/home" script="$directory/home/.gradle/init.d/robolectric-mirror.init.gradle.kts"
  mkdir -p "$home/.gradle/wrapper" "$directory/files"
  publish "$directory/files/mirror" org.robolectric:robolectric:1
  publish "$directory/files/central" org.robolectric:robolectric:1
  publish "$directory/files/central" org.robolectric:published-today:1
  publish "$directory/files/central" com.example:library:1
  start_repositories "$directory" 404
  address="$(cat "$directory/address")"

  step="$(yaml "$REPO/.github/workflows/ci.yml" -r '.jobs.defects.steps[] | select(.name == "Take Robolectric from the mirror").run')"
  (cd "$REPO" && HOME="$home" bash -e -c "$step") || fail "the step of the workflow failed"
  edit "$script" "s|url = uri(\"https://maven-central.storage-download.googleapis.com/maven2\")|url = uri(\"$address/mirror\"); isAllowInsecureProtocol = true|"
  # The distribution of Gradle that is already there.
  ln -s "${GRADLE_USER_HOME:-$HOME/.gradle}/wrapper/dists" "$home/.gradle/wrapper/dists"

  # The repositories are in the settings, as in a generated project, or in the project.
  repositories="repositories { maven(\"$address/central\") { isAllowInsecureProtocol = true } }"
  for mode in FAIL_ON_PROJECT_REPOS PREFER_PROJECT; do
    mkdir "$directory/$mode"
    cat > "$directory/$mode/settings.gradle.kts" <<KOTLIN
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.$mode)
    $([ $mode = PREFER_PROJECT ] || echo "$repositories")
}
KOTLIN
    cat > "$directory/$mode/build.gradle.kts" <<KOTLIN
$([ $mode != PREFER_PROJECT ] || echo "$repositories")
val libraries = configurations.create("libraries")
dependencies {
    libraries("org.robolectric:robolectric:1")
    libraries("org.robolectric:published-today:1")
    libraries("com.example:library:1")
}
tasks.register<Sync>("download") { from(libraries); into(layout.buildDirectory.dir("libraries")) }
KOTLIN
    : > "$directory/requests"
    GRADLE_USER_HOME="$home/.gradle" ./gradlew --console=plain --no-daemon --refresh-dependencies --configuration-cache \
      -p "$directory/$mode" download > "$LOG" 2>&1 < /dev/null || fail_with_log "$mode: the build failed" "$LOG"
    # A library that the mirror does not have comes from the repository of the project.
    expect_requests "$directory" mirror org/robolectric/published-today org/robolectric/robolectric
    expect_requests "$directory" central com/example/library org/robolectric/published-today
    [ "$(ls "$directory/$mode/build/libraries" | tr '\n' ' ')" = "library-1.jar published-today-1.jar robolectric-1.jar " ] ||
      fail "$mode: not every library was downloaded"
  done
}

# Without it, a refusal below could have another cause than the defect.
REQ_android_template_5_4_accepts_a_project_without_a_defect() {
  check_security
  expect_accepted
}

REQ_android_template_5_4_refuses_a_committed_secret() {
  mkdir -p app/src/main/assets
  printf 'token = "%s%s"\n' "$SECRET_START" "$SECRET_END" > app/src/main/assets/service.properties
  commit_all . "Plant a defect"
  check_security
  # First, so that no message below can show it.
  ! grep -qF -e "$SECRET_END" "$LOG" || fail "the output holds the secret"
  expect_reported gitleaks github-pat app/src/main/assets/service.properties
}

REQ_android_template_5_4_refuses_a_web_view_that_ignores_certificate_errors() {
  cat > "$SOURCES/TrustingWebViewClient.kt" <<'KOTLIN'
package com.example.myapp

import android.net.http.SslError
import android.webkit.SslErrorHandler
import android.webkit.WebView
import android.webkit.WebViewClient

class TrustingWebViewClient : WebViewClient() {
    override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
        handler.proceed()
    }
}
KOTLIN
  commit_all . "Plant a defect"
  check_security
  expect_reported mobsfscan android_kotlin_webview_ignore_ssl "$SOURCES/TrustingWebViewClient.kt"
}

REQ_android_template_5_4_refuses_code_that_a_kotlin_rule_of_semgrep_refuses() {
  cat > "$SOURCES/Digest.kt" <<'KOTLIN'
package com.example.myapp

fun digest(data: ByteArray): ByteArray = java.security.MessageDigest.getInstance("MD5").digest(data)
KOTLIN
  commit_all . "Plant a defect"
  check_security
  expect_reported Semgrep kotlin.lang.security.use-of-md5.use-of-md5 "$SOURCES/Digest.kt"
}

# OkHttp 4.9.3 has no known vulnerability. It brings Okio 2.8.0, which has one: CVE-2023-3635.
REQ_android_template_5_7_refuses_a_vulnerable_transitive_dependency() {
  edit app/build.gradle.kts 's/^dependencies {$/&\
    implementation("com.squareup.okhttp3:okhttp:4.9.3")/'
  commit_all . "Plant a defect"
  check_security
  expect_reported OSV-Scanner com.squareup.okio:okio 2.8.0 CVE-2023-3635
}

"$REPO/tests/android/generate.sh" navigation-hilt-room "$PROJECT" || exit 1
"$REPO/ci/install-security-tools.sh" "$TMP_ROOT/security tools" || exit 1
mkdir "$TMP_ROOT/home"
FRESH="$(git -C "$PROJECT" rev-parse HEAD)" && cd "$PROJECT" && use_build_tools "$PROJECT" || exit 1
stop_gradle_at_exit "$PROJECT"

try REQ_android_template_3_1_formats_only_the_given_file
try REQ_android_template_3_3_formats_every_file
try REQ_android_template_3_4_names_a_file_that_does_not_parse
try REQ_android_template_3_5_fast_refuses_a_badly_formatted_file
try REQ_android_template_3_5_fast_refuses_a_failing_test
try REQ_android_template_3_5_lint_waits_for_the_generated_test_code
try REQ_android_template_3_6_fast_refuses_a_lint_warning
try REQ_android_template_3_6_fast_accepts_an_older_library
try REQ_android_template_3_9_full_only_warns_about_a_detekt_finding
try REQ_android_template_4_5_finds_the_quality_plugins_with_other_library_versions
try REQ_android_template_5_2_tries_again_when_a_repository_refuses
try REQ_android_template_5_13_takes_robolectric_from_the_mirror_first
try REQ_android_template_5_4_accepts_a_project_without_a_defect
try REQ_android_template_5_4_refuses_a_committed_secret
try REQ_android_template_5_4_refuses_a_web_view_that_ignores_certificate_errors
try REQ_android_template_5_4_refuses_code_that_a_kotlin_rule_of_semgrep_refuses
try REQ_android_template_5_7_refuses_a_vulnerable_transitive_dependency
finish
