#!/usr/bin/env bash
# groundwork PostToolUse layer check (Claude Code only; Codex ignores hooks/).
#
# After an Edit / Write / MultiEdit of a file inside the source folder of a project that has
# .groundwork/layers, runs the project's layer check and, when it fails, shows the violations to
# Claude (exit 2 + stderr) so the code is moved to the right layer straight away.
#
# - The project is the nearest folder above the edited file that holds .groundwork/layers.
# - Its own scripts/check-layers.sh runs when it has one (the project's rules win); otherwise the
#   plugin's copy (skills/backend-scaffold/scripts/check-layers.sh) does.
# - The whole source folder is checked, so a violation that a file elsewhere causes shows up too.
# - Anything else (no config, a file outside the source folder, other tools) passes silently.
# Dependency: jq (to read the hook's JSON input); without it the hook does nothing.

export LC_ALL=C
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
PLUGIN_CHECK="$HERE/../skills/backend-scaffold/scripts/check-layers.sh"

INPUT="$(cat)"
command -v jq >/dev/null 2>&1 || exit 0
jqr() { printf '%s' "$INPUT" | jq -r "$1" 2>/dev/null | tr -d '\r'; }

case "$(jqr '.tool_name // empty')" in
  Edit|Write|MultiEdit) ;;
  *) exit 0 ;;
esac
FILE="$(jqr '.tool_input.file_path // empty')"
[ -n "$FILE" ] || exit 0
CWD="$(jqr '.cwd // empty')"
[ -n "$CWD" ] || CWD="$PWD"
FILE="$(gw_resolve "$FILE" "$(gw_norm "$CWD")")"

# Nearest folder above the file holding .groundwork/layers.
ROOT="$(dirname "$FILE")"
while [ ! -f "$ROOT/.groundwork/layers" ]; do
  [ "$ROOT" = "/" ] && exit 0
  ROOT="$(dirname "$ROOT")"
done

SRC="$(awk -F= '$1 ~ /^[ \t]*src[ \t]*$/ { v = $2; sub(/#.*/, "", v); gsub(/[ \t\r]/, "", v); print v; exit }' "$ROOT/.groundwork/layers")"
SRC="${SRC:-src}"
SRC="${SRC%/}"
case "$FILE" in
  "$(gw_norm "$ROOT/$SRC")"/*) ;;
  *) exit 0 ;;
esac

CHECK="$ROOT/scripts/check-layers.sh"
[ -f "$CHECK" ] || CHECK="$PLUGIN_CHECK"
[ -f "$CHECK" ] || exit 0

OUT="$(bash "$CHECK" "$ROOT" 2>&1)"
RC=$?
[ "$RC" -eq 0 ] && exit 0

printf 'groundwork layer check failed after this edit (%s):\n\n%s\n\n%s\n' "${CHECK#"$ROOT"/}" "$OUT" \
  "Move the code to the layer the rule allows (see the backend-clean-architecture skill and the project's ARCHITECTURE.md), then carry on. Don't edit the check, .groundwork/layers or its vendor list to make it pass; if you think the rule is wrong here, stop and tell the user." >&2
exit 2
