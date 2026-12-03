#!/usr/bin/env bash
# groundwork command log (Claude Code only; Codex ignores hooks/).
#
# PostToolUse and PostToolUseFailure hook on Bash. Acts only while plans/.groundwork-active exists.
# Records each command and its output in plans/.groundwork-log/<id>.json, written by this hook and never by
# the model (guard.sh blocks writes there), then tells the model the entry id through
# hookSpecificOutput.additionalContext so verify-change can cite it as evidence (log: <id> `excerpt`).
#
# Entry fields: id, time, event, session_id, agent_id, agent_type, tool_use_id, cwd, command,
# status (ok / error), exit (0 on success, N from "Exit code N" on failure, null if unknown),
# interrupted, stdout, stderr (success), output (failure: stdout and stderr interleaved, as Claude Code
# reports them), truncated. Each text field keeps at most GROUNDWORK_LOG_CAP characters (default 64000):
# the start and the end, with a marker saying how much was cut from the middle.
# Dependency: jq. Without it this hook does nothing (guard.sh then blocks every edit anyway).

export LC_ALL=C
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

command -v jq >/dev/null 2>&1 || exit 0
INPUT="$(cat)"
jqr() { printf '%s' "$INPUT" | jq -r "$1" 2>/dev/null; }

[ "$(jqr '.tool_name // empty')" = "Bash" ] || exit 0
EVENT="$(jqr '.hook_event_name // "PostToolUse"')"
CWD="$(jqr '.cwd // empty')"
[ -n "$CWD" ] || CWD="$PWD"

ROOT="$(gw_find_root "$CWD")" || ROOT=""
if [ -z "$ROOT" ] && [ -n "$CLAUDE_PROJECT_DIR" ] && [ -f "$CLAUDE_PROJECT_DIR/plans/$GW_MARKER_NAME" ]; then
  ROOT="$(gw_norm "$CLAUDE_PROJECT_DIR")"
fi
[ -n "$ROOT" ] || exit 0   # no groundwork chain running: do nothing

LOGDIR="$ROOT/plans/$GW_LOG_NAME"
mkdir -p "$LOGDIR" 2>/dev/null || exit 0

# A new, unused id: <date>-<time>-<6 hex>. The file is claimed with noclobber so two hooks never share one.
ID=""
for _ in 1 2 3 4 5 6 7 8; do
  RND="$(od -An -N3 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')"
  [ -n "$RND" ] || RND="$(printf '%06x' $(( (RANDOM << 9) ^ RANDOM ^ $$ )) | cut -c1-6)"
  CAND="$(date +%Y%m%d-%H%M%S)-$RND"
  if ( set -C; : > "$LOGDIR/$CAND.json" ) 2>/dev/null; then ID="$CAND"; break; fi
done
[ -n "$ID" ] || exit 0

CAP="${GROUNDWORK_LOG_CAP:-64000}"
case "$CAP" in ''|*[!0-9]*) CAP=64000 ;; esac

printf '%s' "$INPUT" | jq --arg id "$ID" --arg time "$(date '+%Y-%m-%dT%H:%M:%S%z')" --argjson cap "$CAP" '
  def cut: if type == "string" and length > $cap
           then .[0:($cap / 2 | floor)] + "\n... [groundwork log: \(length - $cap) characters truncated] ...\n" + .[(length - ($cap / 2 | floor)):]
           else . end;
  def long: type == "string" and length > $cap;
  (.tool_response) as $r
  | (if .hook_event_name == "PostToolUseFailure" then
       (.error // "" | tostring) as $e
       | ($e | capture("^Exit code (?<n>-?[0-9]+)") // null) as $m
       | { status: "error",
           exit: (if $m then ($m.n | tonumber) else null end),
           interrupted: (.is_interrupt // false),
           output: (if $m then ($e | sub("^Exit code -?[0-9]+\n?"; "")) else $e end) }
     elif ($r | type) == "object" then
       { status: "ok",
         exit: (if $r.interrupted == true then null else 0 end),
         interrupted: ($r.interrupted // false),
         stdout: ($r.stdout // ""),
         stderr: ($r.stderr // "") }
       + (if $r.backgroundTaskId then { background_task_id: $r.backgroundTaskId } else {} end)
     else
       { status: "ok", exit: null, interrupted: false, output: ($r // "" | tostring) }
     end) as $res
  | { id: $id, time: $time, event: .hook_event_name,
      session_id: (.session_id // null), agent_id: (.agent_id // null), agent_type: (.agent_type // null),
      tool_use_id: (.tool_use_id // null), cwd: (.cwd // null),
      command: (.tool_input.command // "") }
    + $res
    + { truncated: ([$res.stdout, $res.stderr, $res.output] | map(long) | any) }
  | with_entries(if (.key == "stdout" or .key == "stderr" or .key == "output") then .value |= cut else . end)
' > "$LOGDIR/$ID.json" 2>/dev/null || { rm -f "$LOGDIR/$ID.json"; exit 0; }

jq -nc --arg ev "$EVENT" --arg id "$ID" '{
  hookSpecificOutput: {
    hookEventName: $ev,
    additionalContext: ("groundwork command log: this command and its output are recorded as log entry " + $id + " (plans/.groundwork-log/" + $id + ".json). To use this output as evidence in a verification file, cite it as: log: " + $id + " `<short excerpt copied exactly from the output>`")
  }
}'
exit 0
