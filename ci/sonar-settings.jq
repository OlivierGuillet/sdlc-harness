# Reads the text of a sonar-project.properties, which has the format of Java properties. ci/sonar.sh and
# ci/stored-coverage.sh include it. When a name comes twice, the last one wins.

# Reads the escapes of a name or a value, as a list of code points.
def read: [scan("\\\\u[0-9A-Fa-f]{4}|\\\\[^u]|[^\\\\]+")
  | if test("^\\\\u") then [reduce (.[2:] | ascii_downcase | explode[]) as $digit
      (0; . * 16 + $digit - (if $digit > 57 then 87 else 48 end))]
    elif test("^\\\\") then .[1:] as $letter | {t: "\t", n: "\n", r: "\r", f: "\f"}[$letter] // $letter | explode
    else explode end] | add // [];

# A line that ends with an odd number of "\" goes on with the next one. A comment does not.
def logical_lines:
  reduce (gsub("\r\n?"; "\n") | split("\n")[] | sub("^[ \t\f]+"; "")) as $line ({lines: [], start: null};
    if .start == null and ($line | test("^([#!]|$)")) then .
    elif $line | match("\\\\*$").length % 2 == 1 then .start = (.start // "") + $line[:-1]
    else .lines += [(.start // "") + $line] | .start = null end)
  | .lines[], (.start // empty);

# settings: the names and the values in the order of the file, as lists of code points
def settings: [logical_lines
  | capture("^(?<name>([^\\\\ \t\f=:]|\\\\.)*)[ \t\f]*[=:]?[ \t\f]*(?<value>.*)$")
  | {name: (.name | read), value: (.value | read)}];
