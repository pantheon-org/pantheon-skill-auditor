#!/usr/bin/env bash
#
# usage-page.sh
#
# Keeps the usage reports of the action and turns them into a page.
#
#   usage-page.sh receive <comment file>   checks the report in a comment and keeps it
#   usage-page.sh render                   prints the page
#
# A report is data from a stranger. It is checked against .github/usage-report.schema.json,
# the only place its shape is written, and an unknown field is refused. What passes holds
# no character that could start a command or Markdown.
#
# The newest report of a repository is kept as <DATA>/<owner>/<name>.json. The branch that
# holds the files has the earlier ones in its history.
#
# Env:   DATA (the folder of reports), TODAY (YYYY-MM-DD), SCHEMA (default: the file above)
# Needs: jq
# Exit:  0 done, 1 the report is refused, 2 wrong use

set -euo pipefail

schema="${SCHEMA:-$(dirname "$0")/../usage-report.schema.json}"

refuse() {
  echo "The report is refused: $1" >&2
  exit 1
}

receive() {
  local json report repository
  [ "$(wc -c < "$1")" -le 4096 ] || refuse "it is longer than 4096 bytes"
  [ "$(grep -c '^```' "$1" || true)" = 2 ] || refuse "the comment does not hold one JSON block"
  # shellcheck disable=SC2016 # the backticks are a Markdown fence
  json="$(sed -n '/^```json$/,/^```$/p' "$1" | sed '1d;$d')"
  # `broken` names the first rule of the schema that a field breaks, or nothing.
  report="$(jq -c --slurpfile schema "$schema" '
    def kind: if type == "number" and . == floor then "integer" else type end;
    def broken($rule):
      if kind != $rule.type then "is not of type \($rule.type)"
      elif $rule.enum and (. as $value | $rule.enum | index([$value]) == null) then "has a value that is not listed"
      # `$` also matches before a last line break, so control characters are refused on their own.
      elif $rule.pattern and ((test($rule.pattern) | not) or test("[[:cntrl:]]")) then "has a form that is not allowed"
      elif $rule.minimum != null and . < $rule.minimum then "is too small"
      elif $rule.maximum != null and . > $rule.maximum then "is too large"
      else empty end;
    $schema[0] as $s
    | if type != "object" then error("it is not an object") else . end
    | if (keys - ($s.properties | keys)) != [] then error("it has a field the schema does not name") else . end
    | ($s.required - keys) as $missing
    | if $missing != [] then error("\($missing[0]) is missing") else . end
    | . as $report
    | ([keys[] as $key | ($report[$key] | broken($s.properties[$key])) as $why | "\($key) \($why)"][0]) as $first
    | if $first then error($first) else . end' <<< "$json" 2>&1)" || refuse "${report##*: }"
  [ -n "$report" ] || refuse "the JSON block is empty"
  # Two JSON values would pass one at a time and then be kept as one broken file.
  [ "$(wc -l <<< "$report" | tr -d ' ')" = 1 ] || refuse "it is more than one report"
  repository="$(jq -r .repository <<< "$report")"
  mkdir -p "$DATA/${repository%%/*}"
  jq --arg received "$TODAY" '{received: $received, report: .}' <<< "$report" > "$DATA/$repository.json"
  echo "Kept the report of $repository."
}

render() {
  local all
  all="$(find "$DATA" -mindepth 2 -maxdepth 2 -name '*.json' -not -path '*/.git/*' -exec cat {} + | jq -s 'sort_by(.report.repository | ascii_downcase)')"
  cat << 'END'
The repositories that use the skill-auditor action and chose to say so. A repository that did not turn on `report-usage` is not listed, so this is not everyone. GitHub confirmed the name of each one. [What a report holds](https://github.com/pantheon-org/pantheon-skill-auditor#tell-us-you-use-it).

Please do not comment here, rename this issue or close it: the reports arrive as comments, and each one rebuilds this page.

END
  if [ "$all" = "[]" ]; then
    echo "No repository has reported yet."
    return
  fi
  jq -r '
    "## Auditor versions in use\n",
    "| Auditor | Repositories |", "|---|---|",
    (group_by(.report.auditor_version) | sort_by(-length)[] | "| \(.[0].report.auditor_version) | \(length) |"),
    "\n## Repositories\n",
    "| Repository | Last report | Auditor | Action | Skills | Fails on | Lowest grade | Saves audits |",
    "|---|---|---|---|---|---|---|---|",
    (.[] | .received as $day | .report
      | "| [`\(.repository)`](https://github.com/\(.repository)) | \($day) | \(.auditor_version) | \(.action_version) | \(.skills) | \(.fail_on) | \(.min_grade) | \(if .save_audits then "yes" else "no" end) |")
  ' <<< "$all"
}

case "${1:-}" in
  receive)
    [ $# -eq 2 ] || {
      echo "usage: usage-page.sh receive <comment file>" >&2
      exit 2
    }
    receive "$2"
    ;;
  render) render ;;
  *)
    echo "usage: usage-page.sh receive <comment file> | render" >&2
    exit 2
    ;;
esac
