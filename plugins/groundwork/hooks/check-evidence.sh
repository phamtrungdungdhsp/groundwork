#!/usr/bin/env bash
# groundwork evidence check (Claude Code only; Codex ignores hooks/).
#
# Stop and SubagentStop hook. Acts only while plans/.groundwork-active exists and the verification file of
# the plan it names (plans/<timestamp>-<slug>-verification.md) exists. Then every case in that file
# marked pass must cite the command log: a line such as
#
#   **Evidence:** log: 20261203-142501-a1b2c3 `HTTP/1.1 409 Conflict`
#
# where the id is an entry in plans/.groundwork-log/ (written by log.sh, never by the model) and the excerpt
# in backticks appears in that entry's output (whitespace runs count as one space). It reports:
#   - a case marked pass that cites no valid entry
#   - a cited entry that doesn't exist, or whose output doesn't contain the excerpt (in any case)
#   - an ID marked pass in a summary table with no case section that backs it
# On problems it exits 2 with the list on stderr, which keeps the agent working so it fixes the citation,
# runs the case again, or changes the result to not verified. When stop_hook_active is true (the agent is
# already continuing because of a stop hook) it lets the stop through, so it never loops.
# Dependency: jq. Without it this hook does nothing.

export LC_ALL=C
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

command -v jq >/dev/null 2>&1 || exit 0
INPUT="$(cat)"
jqr() { printf '%s' "$INPUT" | jq -r "$1" 2>/dev/null | tr -d '\r'; }

[ "$(jqr '.stop_hook_active // false')" = "true" ] && exit 0

CWD="$(jqr '.cwd // empty')"
[ -n "$CWD" ] || CWD="$PWD"
ROOT="$(gw_find_root "$CWD")" || ROOT=""
if [ -z "$ROOT" ] && [ -n "$CLAUDE_PROJECT_DIR" ] && [ -f "$CLAUDE_PROJECT_DIR/plans/$GW_MARKER_NAME" ]; then
  ROOT="$(gw_norm "$CLAUDE_PROJECT_DIR")"
fi
[ -n "$ROOT" ] || exit 0

PLAN_REL="$(gw_field "$ROOT/plans/$GW_MARKER_NAME" plan)"
[ -n "$PLAN_REL" ] || exit 0
PLAN="$(gw_resolve "$PLAN_REL" "$ROOT")"
VER="${PLAN%.md}-verification.md"
[ -f "$VER" ] || exit 0
LOGDIR="$ROOT/plans/$GW_LOG_NAME"
MIN_EXCERPT=6

# Parse the verification file into records:
#   CASE <tab> id <tab> result      one per case section (### <id> <title>)
#   CITE <tab> id <tab> logid <tab> excerpt
#   TPASS <tab> id                  a summary-table row marked pass
RECORDS="$(awk '
  function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
  function flush() { if (cur != "") print "CASE\t" cur "\t" res; cur = ""; res = "" }
  { line = $0; sub(/\r$/, "", line) }
  /^```/ { fence = !fence; next }
  fence { next }
  /^##?[ \t]/ { flush(); next }
  /^###[ \t]/ {
    flush()
    h = line; sub(/^###[ \t]+/, "", h)
    if (match(h, /^[0-9]+(\.[0-9A-Za-z]+)+/)) cur = substr(h, RSTART, RLENGTH)
    next
  }
  /^\|/ {
    n = split(line, c, "|")
    if (n >= 4) {
      id = trim(c[2]); r = tolower(trim(c[3])); gsub(/[*_`]/, "", r); gsub(/[*_`]/, "", id)
      if (id ~ /^[0-9]+(\.[0-9A-Za-z]+)+$/ && r ~ /^pass/) print "TPASS\t" id
    }
  }
  cur != "" {
    l = tolower(line)
    if (l ~ /^[ \t]*[*_]*result[*_ ]*:/) {
      r = l; sub(/^[ \t]*[*_]*result[*_ ]*:[*_ ]*/, "", r); res = trim(r)
    }
    rest = line
    while (match(rest, /log:[ \t]*[A-Za-z0-9._-]+[ \t]*`[^`]*`/)) {
      m = substr(rest, RSTART, RLENGTH); rest = substr(rest, RSTART + RLENGTH)
      sub(/^log:[ \t]*/, "", m)
      lid = m; sub(/[ \t]*`.*$/, "", lid)
      ex = m; sub(/^[^`]*`/, "", ex); sub(/`$/, "", ex)
      print "CITE\t" cur "\t" lid "\t" ex
    }
  }
  END { flush() }
' "$VER")"

PROBLEMS=""
add() { PROBLEMS="$PROBLEMS- $1"$'\n'; }
GOOD_IDS=" "     # case IDs with at least one valid citation
PASS_IDS=" "     # case IDs whose section says pass
SECT_IDS=" "

while IFS=$'\t' read -r kind id a b; do
  case "$kind" in
    CITE)
      if ! printf '%s' "$a" | grep -qE '^[0-9]{8}-[0-9]{6}-[0-9a-f]+$' || [ ! -f "$LOGDIR/$a.json" ]; then
        add "$id: cites log $a, which is not an entry in plans/$GW_LOG_NAME/."
        continue
      fi
      ok="$(jq -r --arg ex "$b" --argjson min "$MIN_EXCERPT" '
        def norm: gsub("\\s+"; " ") | ltrimstr(" ") | rtrimstr(" ");
        ($ex | norm) as $e
        | if ($e | length) < $min then "short"
          elif ([.stdout, .stderr, .output] | map(select(type == "string") | norm) | any(contains($e))) then "ok"
          else "missing" end
      ' "$LOGDIR/$a.json" 2>/dev/null)"
      case "$ok" in
        ok) GOOD_IDS="$GOOD_IDS$id " ;;
        short) add "$id: the excerpt cited from log $a is too short to show anything (at least $MIN_EXCERPT characters): \`$b\`" ;;
        *) add "$id: the excerpt \`$b\` is not in the output recorded in log $a." ;;
      esac ;;
    CASE)
      SECT_IDS="$SECT_IDS$id "
      case "$a" in pass*) PASS_IDS="$PASS_IDS$id " ;; esac ;;
  esac
done <<EOF
$RECORDS
EOF

for id in $PASS_IDS; do
  case "$GOOD_IDS" in *" $id "*) ;; *) add "$id: marked pass, but cites no command log entry whose output shows the result." ;; esac
done
while IFS=$'\t' read -r kind id _; do
  [ "$kind" = TPASS ] || continue
  case "$SECT_IDS" in
    *" $id "*) case "$PASS_IDS" in *" $id "*) ;; *) add "$id: the summary table says pass, but its case section doesn't." ;; esac ;;
    *) add "$id: the summary table says pass, but there is no case section (### $id ...) with its evidence." ;;
  esac
done <<EOF
$RECORDS
EOF

[ -z "$PROBLEMS" ] && exit 0

{
  printf 'groundwork evidence check: %s has results the command log does not back:\n\n%s\n' "${VER#"$ROOT"/}" "$PROBLEMS"
  printf 'A pass needs evidence the command log recorded. For each item: cite the log entry of the command whose output shows the result, as  log: <id> `<excerpt copied exactly from that output>`  (the id is the one groundwork reported after the command ran), or run the case again, or change its result to not verified and say why. Do not touch plans/%s/.\n' "$GW_LOG_NAME"
} >&2
exit 2
