#!/usr/bin/env bash
# Turns the coverages that the Mac stored in the repository of an iOS project into the reports that Sonar reads.
# ci/sonar.sh sends them.
#
#   ci/stored-coverage.sh <project> <reports>
#
# The project is a checkout that has sonar-project.properties. The coverages are the references
# refs/harness/coverage/<UTC date and time>-<tree> that scripts/store-coverage.sh writes. In <reports>:
#   coverage.xml  the lines of each application file whose content was measured. It does not name a file in which Xcode
#                 measured no line: either it has nothing to run, or it is in no tested target. Since it is not in
#                 missing.txt either, Sonar counts at 0 % the lines that it finds executable there.
#   tests.xml     the tests of the coverage that is the closest to the checkout
#   missing.txt   the application files without coverage, one per line. It is written last, so that the three reports
#                 are complete when it exists.
#
# Environment: GH_TOKEN and GITHUB_REPOSITORY, to fetch the references from GitHub. Without GH_TOKEN, those that the
# checkout has are used. The status is 1 when they cannot be fetched, even though the reports are written, and when
# there is no report. It is 0 otherwise, even without any coverage. For the tests, STORED_COVERAGE_TOTAL_LIMIT is the
# size in bytes of the coverages that are read, 200 MB by default.
set -uo pipefail
unset CDPATH

HARNESS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)" # where jq finds sonar-settings.jq
REFERENCES=refs/harness/coverage

# In bytes, for one coverage and for all of them. 50,000 lines of Swift take less than 1 MB. Beyond the second limit,
# the oldest ones are not read.
COVERAGE_LIMIT=5000000
TOTAL_LIMIT="${STORED_COVERAGE_TOTAL_LIMIT:-200000000}"

WORK="" # temporary directory

say() { printf 'stored-coverage.sh: %s\n' "$*"; }
fail() { say "$*" >&2; exit 1; }

# fetch: gets the references from GitHub. git asks the function for the password of this server only, so the token is
# neither an argument nor in the configuration of the repository.
fetch() {
  local server="${GITHUB_SERVER_URL:-https://github.com}"
  local address="$server/${GITHUB_REPOSITORY:-}"
  if [ -z "${GITHUB_REPOSITORY:-}" ]; then
    say "the stored coverages could not be fetched, because GITHUB_REPOSITORY is missing." >&2
    return 1
  fi
  GIT_TERMINAL_PROMPT=0 GIT_ASKPASS="" git -c credential.helper= \
    -c "credential.$server.helper=!f() { printf 'username=x-access-token\npassword=%s\n' \"\$GH_TOKEN\"; }; f" \
    fetch --quiet --no-tags --no-write-fetch-head --no-recurse-submodules -- "$address" "+$REFERENCES/*:$REFERENCES/*" \
    < /dev/null && return
  say "the stored coverages could not be fetched from $address. The reason is above." >&2
  return 1
}

# describe_files: writes the Swift files of the checkout in $WORK/files, the git blob of each in $WORK/blobs and its
# number of lines in $WORK/counts. As the Mac does, it takes the content on the disk.
describe_files() {
  local file
  git ls-files -z --cached --others --exclude-standard -- '*.swift' > "$WORK/listed" || return
  while IFS= read -r -d '' file; do
    [ ! -f "$file" ] || printf '%s\0' "$file"
  done < "$WORK/listed" > "$WORK/files"
  : > "$WORK/blobs"; : > "$WORK/counts"
  [ -s "$WORK/files" ] || return 0
  xargs -0 git hash-object -- < "$WORK/files" > "$WORK/blobs" || return
  xargs -0 grep -ach '' -- < "$WORK/files" > "$WORK/counts" || true # it fails for an empty file, after its 0
}

# read_coverages: prints the coverages, the newest first, each on one line. The lines between them are empty. A line
# end has no meaning in JSON outside a string, and cannot be in a string. The option -Z needs git 2.42.
# In $WORK/found: how many references there are, how many coverages are too big, and how many are beyond the total size.
read_coverages() {
  local date="[0-9]{4}(0[1-9]|1[0-2])(0[1-9]|[12][0-9]|3[01])T([01][0-9]|2[0-3])[0-5][0-9][0-5][0-9]Z"
  git for-each-ref --sort=-refname --format='%(refname)' "$REFERENCES" |
    { grep -E "^$REFERENCES/$date-[0-9a-f]+\$" || true; } | sed 's/$/:coverage.json/' | # there may be none
    git cat-file --batch-check='%(objectname) %(objecttype) %(objectsize)' |
    awk -v one="$COVERAGE_LIMIT" -v all="$TOTAL_LIMIT" -v found="$WORK/found" '
      $2 != "blob" { next } # such as "<name> missing"
      $3 > one { big++; next }
      { total += $3; if (total <= all) print $1; else beyond++ }
      END { print NR, big + 0, beyond + 0 > found }' | tr '\n' '\0' |
    git cat-file -Z --batch='' | tr '\n\0' ' \n'
}

# convert: prints {coverage, tests, missing, message, read}: the text of each report, what to say in the log, and the
# number of coverages that could be read.
# What the coverages hold is data: a path is only used when the checkout has it, and a number is written again.
convert() {
  jq -L "$HARNESS" -Rn --rawfile files "$WORK/files" --rawfile blobs "$WORK/blobs" --rawfile counts "$WORK/counts" \
    --rawfile project sonar-project.properties '
    include "sonar-settings";
    def list($name): # the last value of a setting, which is a line of CSV
      [$project | settings[] | {name: (.name | implode | gsub("^\\s+|\\s+$"; "")), value} | select(.name == $name)]
      | (last.value // []) | implode
      | [scan("(?:^|,)\\s*(?:\"((?:[^\"]|\"\")*)\"\\s*(?=,|$)|([^,]*))")
        | if .[0] then .[0] | gsub("\"\""; "\"") else .[1] end | gsub("^\\s+|\\s+$"; "") | select(. != "")];
    def directories($name): list($name) | map(gsub("^(\\./+)+|/+$"; "") | if . == "" then "." else . end);
    def is_under($directories): . as $path | any($directories[]; . as $directory
      | $directory == "." or $path == $directory or ($path | startswith($directory + "/")));
    # The patterns of Sonar, as its class WildcardPattern reads them.
    def patterns($name): list($name) | map(gsub("\\\\"; "/") | ltrimstr("/")
      | [scan("\\*\\*/|\\*\\*|\\*|\\?|[^*?]+")
        | {"**/": "(.*/|)", "**": ".*", "*": "[^/]*", "?": "[^/]"}[.] // gsub("(?<sign>[][()^$.{}+|])"; "\\\(.sign)")]
      | "\\A" + join("") + "\\z");
    def matches($patterns): . as $path | any($patterns[]; . as $pattern | $path | test($pattern));

    # XML does not accept these characters, or changes them.
    def has_control: test("[\u0000-\u001f\ufffe\uffff]");
    def attribute: gsub("[\u0000-\u001f\ufffe\uffff]"; " ") | @html;

    # The lines of a file as [number, covered], or nothing when they are not those of a file of this length: Sonar
    # would refuse the whole report.
    def measured($count): try (split(",")
      | map(split(":") | [(.[0] | tonumber | floor), {"0": false, "1": true}[.[1]]])
      | select(all(.[]; .[0] >= 1 and .[0] <= $count and .[1] != null))) catch empty;

    directories("sonar.tests") as $tests
    | (directories("sonar.sources") | if . == [] then ["."] else . end) as $sources
    | patterns("sonar.exclusions") as $ignored | patterns("sonar.coverage.exclusions") as $uncounted
    | [[$files | split("\u0000")[:-1][]], [$blobs | split("\n")[:-1][]], [$counts | split("\n")[:-1][] | tonumber]]
    | if (map(length) | unique | length) != 1 then error("git or grep does not describe each Swift file") else . end
    | (transpose | map({path: .[0], blob: .[1], count: .[2], is_test: (.[0] | is_under($tests))})
      | sort_by(.path)) as $files

    # The best coverage first: the one with the most files that are identical, then the newest. sort_by keeps the order.
    | ([inputs | fromjson? | select(type == "object" and .version == 1 and (.files | type) == "object") as $coverage
        | {tests: $coverage.tests, lines: ([$files[] as $file | $coverage.files[$file.path]
          | select(type == "object" and .blob == $file.blob) | {key: $file.path, value: .lines}] | from_entries)}]
      | sort_by(-(.lines | length))) as $coverages

    | [$files[] | select((.is_test | not) and (.path | is_under($sources) and (matches($ignored) | not)))
        | .count as $count | .path as $path
        | .lines = if $path | has_control then null else first($coverages[].lines[$path] | measured($count)) // null end
      ] as $application
    | [$application[] | select(.lines == null and (.path | matches($uncounted) | not)) | .path] as $missing
    | ([$files[] | select(.is_test and (.path | has_control | not)) | {key: .path, value: .blob}]
      | from_entries) as $test_blobs
    | {
        coverage: (["<coverage version=\"1\">", ($application[] | select(.lines != null and .lines != [])
          | "<file path=\"\(.path | attribute)\">",
            (.lines[] | "<lineToCover lineNumber=\"\(.[0])\" covered=\"\(.[1])\"/>"),
            "</file>"), "</coverage>"] | join("\n")),
        tests: (["<testExecutions version=\"1\">",
          ([$coverages[0].tests | arrays[] | objects
              | select((.file | type) == "string" and (.name | type) == "string" and .blob
                and $test_blobs[.file] == .blob)]
            | group_by(.file)[] | "<file path=\"\(.[0].file | attribute)\">",
              (.[] | "<testCase name=\"\(.name | attribute)\" duration=\"\(
                  [[.ms | numbers, 0] | max, 86400000] | min | floor)\">"
                + ({Failed: "<failure message=\"Failed\"/>", Skipped: "<skipped message=\"Skipped\"/>"}[.result | strings]
                  // "")
                + "</testCase>"), "</file>"), "</testExecutions>"] | join("\n")),
        # In a pattern of Sonar, "?" is any character.
        missing: ($missing | map(gsub("[\r\n]"; "?") + "\n") | join("")),
        message: ("\($missing | length) application files without coverage, "
          + "\([$application[].lines | select(. != null and . != [])] | length) with one, "
          + "\([$application[].lines | select(. == [])] | length) in which Xcode measured nothing."),
        read: ($coverages | length)
      }'
}

[ "$#" -eq 2 ] || fail "usage: ci/stored-coverage.sh <project> <reports>"
for tool in git jq; do command -v "$tool" > /dev/null 2>&1 || fail "$tool is not installed."; done
mkdir -p -- "$2" && reports="$(cd -- "$2" && pwd -P)" || fail "the directory of the reports cannot be created."
rm -f "$reports/missing.txt" "$reports/coverage.xml" "$reports/tests.xml" || exit 1
cd -- "$1" || fail "there is no project in $1."
[ -f sonar-project.properties ] || fail "this project has no sonar-project.properties, so it sends nothing to Sonar."

export LC_ALL=C # the order of the names, and bytes rather than characters
trap '[ -z "$WORK" ] || rm -rf "${WORK:?}"' EXIT
trap 'exit 1' HUP INT TERM
WORK="$(mktemp -d "$reports/work.XXXXXX")" || fail "no temporary directory can be created."

status=0
[ -z "${GH_TOKEN:-}" ] || fetch || status=1
unset GH_TOKEN

describe_files || fail "git cannot list the files of the project."
read_coverages | convert > "$WORK/reports.json" || fail "the stored coverages could not be converted."
for report in coverage.xml tests.xml missing.txt; do
  jq -j --arg name "${report%.*}" '.[$name]' "$WORK/reports.json" > "$WORK/$report" &&
    mv -f "$WORK/$report" "$reports/$report" || fail "$report could not be written."
done

say "$(jq -r .message "$WORK/reports.json")"
read -r found big beyond < "$WORK/found"
left=$((found - $(jq .read "$WORK/reports.json")))
if [ "$left" -eq 0 ]; then say "$found stored coverages were found."
else
  say "$found stored coverages were found. $left were left out: $big too big, $beyond beyond the total size," \
    "$((left - big - beyond)) unreadable."
fi
exit "$status"
