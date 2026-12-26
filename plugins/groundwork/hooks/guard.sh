#!/usr/bin/env bash
# groundwork PreToolUse guard (Claude Code only; Codex ignores hooks/).
#
# Protects the command log, plans/.groundwork-log/, which log.sh writes and check-evidence.sh reads:
# blocks any Edit / Write / MultiEdit / NotebookEdit / Bash call that writes, moves or deletes something
# inside it, or deletes or replaces a folder holding it. Reading it is fine. It acts whether or not
# plans/.groundwork-active exists, so the log can't be changed by removing the marker first.
# A block exits 2 with the reason on stderr, which Claude Code shows to the model.
#
# Bash commands are checked with a heuristic parser (redirections, tee, sed -i, cp/mv/rm, git clean,
# inline interpreter code, ...). It is not airtight.
# Dependency: jq (to read the hook's JSON input).

export LC_ALL=C
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
# shellcheck source=analyze.sh
. "$HERE/analyze.sh"


block() {
  printf 'groundwork blocked this tool call: %s\n\n%s\n\n%s\n' "$1" \
    "Never change, move or delete the command log, through Bash or another tool. If you only meant to read the log, or to write a file somewhere else, that is fine: split the command so no single command both names the log and writes files (read the log with the Read tool or cat, then write in a separate command), and carry on. If you did mean to change the log, stop and tell the user." \
    "plans/$GW_LOG_NAME/ is the command log groundwork records after each Bash command; it is what makes a pass in the verification file count. Only groundwork's hook writes it. Read it if you need to, but never change it." >&2
  exit 2
}

INPUT="$(cat)"

if ! command -v jq >/dev/null 2>&1; then
  # Without jq nothing is logged (log.sh needs it too); still refuse anything that names the log.
  case "$INPUT" in *"$GW_LOG_NAME"*) block "jq is not installed, so groundwork cannot check this tool call, and it refers to plans/$GW_LOG_NAME. Ask the user to install jq." ;; esac
  exit 0
fi

jqr() { printf '%s' "$INPUT" | jq -r "$1" 2>/dev/null | tr -d '\r'; }

TOOL="$(jqr '.tool_name // empty')"
CWD="$(jqr '.cwd // empty')"
[ -n "$CWD" ] || CWD="$PWD"
CWD="$(gw_norm "$CWD")"

# in_log PATH: PATH is a command log folder or something inside one.
in_log() { case "$1" in */"$GW_LOG_NAME"|*/"$GW_LOG_NAME"/*) return 0 ;; *) return 1 ;; esac; }

case "$TOOL" in
  Edit|Write|MultiEdit|NotebookEdit)
    FP="$(jqr '.tool_input.file_path // .tool_input.notebook_path // empty')"
    [ -n "$FP" ] || exit 0
    P="$(gw_resolve "$FP" "$CWD")"
    in_log "$P" && block "${P} is in the groundwork command log, which the agent never writes."
    exit 0 ;;
  Bash) ;;
  *) exit 0 ;;
esac

CMD="$(jqr '.tool_input.command // empty')"
[ -n "$CMD" ] || exit 0

# Existing command logs a command here could delete: in this folder or an ancestor, and in the project.
LOGDIRS=()
d="$CWD"
while :; do
  [ -d "$d/plans/$GW_LOG_NAME" ] && LOGDIRS+=("$d/plans/$GW_LOG_NAME")
  [ "$d" = "/" ] && break
  d="$(dirname "$d")"
done
if [ -n "$CLAUDE_PROJECT_DIR" ] && [ -d "$CLAUDE_PROJECT_DIR/plans/$GW_LOG_NAME" ]; then
  LOGDIRS+=("$(gw_norm "$CLAUDE_PROJECT_DIR")/plans/$GW_LOG_NAME")
fi

# Nothing to protect nearby and the command doesn't name the log: skip the parsing.
case "$CMD" in *"$GW_LOG_NAME"*) ;; *) [ ${#LOGDIRS[@]} -gt 0 ] || exit 0 ;; esac

under() { [ "$1" = "$2" ] || case "$1" in "$2"/*) return 0 ;; *) return 1 ;; esac; }

gw_analysis_init "$CWD"

gw_analyze "$CMD" "$CWD"

if [ ${#LOGDIRS[@]} -gt 0 ] && [ -n "$WIPE" ]; then
  block "$WIPE can delete plans/$GW_LOG_NAME, the command log."
fi
# A command that names the log and writes in a way the parser cannot follow (a variable path, xargs,
# git reset/stash/apply, ...) is blocked. Inline interpreter code is blocked only when one line both
# names the log and writes, so code that reads the log and writes another file (a verification file) runs.
case "$CMD" in
  *"$GW_LOG_NAME"*)
    [ -n "$UNKNOWN" ] && block "this command refers to plans/$GW_LOG_NAME and can change files in a way groundwork cannot check ($UNKNOWN)."
    if [ -n "$INLINE" ] && printf '%s\n' "$INLINE" | grep -F "$GW_LOG_NAME" | grep -qE "$WRITE_RE"; then
      block "this command has inline code that names plans/$GW_LOG_NAME and writes files on the same line."
    fi ;;
esac
for KT in "${TARGETS[@]}"; do
  K="${KT:0:1}"; T="${KT:1}"
  LIT="${T%%[*?[]*}"
  in_log "${LIT%/}" && block "this command writes, moves or deletes $T, which is in the groundwork command log."
  [ "$K" = D ] || continue
  for L in "${LOGDIRS[@]}"; do
    case "$T" in
      *[*?[]*)
        # shellcheck disable=SC2053
        if [[ $L == $T ]] || [[ $L == $T/* ]]; then block "this command deletes or replaces $T, which matches or holds the groundwork command log $L."; fi ;;
      *) under "$L" "$T" && block "this command deletes or replaces $T, which holds the groundwork command log $L." ;;
    esac
  done
done

exit 0
