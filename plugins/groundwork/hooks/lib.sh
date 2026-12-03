# Shared helpers for the groundwork hooks (sourced, not run).
# Plain bash, compatible with bash 3.2 (macOS). No dependencies besides coreutils.

GW_MARKER_NAME=".groundwork-active"
GW_APPROVED_NAME=".groundwork-approved"
GW_LOG_NAME=".groundwork-log"

# gw_sha256 FILE -> prints the hex sha256 of FILE, or nothing if it can't.
gw_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" 2>/dev/null | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" 2>/dev/null | awk '{print $1}'
  elif command -v openssl >/dev/null 2>&1; then
    openssl dgst -sha256 "$1" 2>/dev/null | awk '{print $NF}'
  fi
}

# gw_norm PATH -> lexically normalized absolute path (resolves . and .., no symlinks).
gw_norm() {
  local p="$1" out="" part rest
  local -a parts
  parts=()
  rest="${p#/}"
  while [ -n "$rest" ]; do
    case "$rest" in
      */*) part="${rest%%/*}"; rest="${rest#*/}" ;;
      *) part="$rest"; rest="" ;;
    esac
    case "$part" in
      ''|.) ;;
      ..) if [ "${#parts[@]}" -gt 0 ]; then unset "parts[$((${#parts[@]} - 1))]"; parts=("${parts[@]}"); fi ;;
      *) parts+=("$part") ;;
    esac
  done
  for part in "${parts[@]}"; do out="$out/$part"; done
  [ -z "$out" ] && out="/"
  printf '%s' "$out"
}

# gw_resolve PATH BASE -> absolute normalized path; ~ expands to $HOME.
gw_resolve() {
  local p="$1" base="$2"
  case "$p" in
    "~") p="$HOME" ;;
    "~/"*) p="$HOME/${p#\~/}" ;;
  esac
  case "$p" in
    /*) ;;
    *) p="$base/$p" ;;
  esac
  gw_norm "$p"
}

# gw_find_root DIR -> prints the nearest ancestor of DIR (inclusive) holding plans/.groundwork-active.
gw_find_root() {
  local d
  d="$(gw_norm "$1")"
  while :; do
    if [ -f "$d/plans/$GW_MARKER_NAME" ]; then printf '%s' "$d"; return 0; fi
    [ "$d" = "/" ] && return 1
    d="$(dirname "$d")"
  done
}

# gw_field FILE KEY -> value of the first "KEY: value" line (trimmed).
gw_field() {
  [ -f "$1" ] || return 0
  awk -v k="$2" '
    { line=$0; sub(/\r$/, "", line) }
    index(line, k ":") == 1 { v=substr(line, length(k) + 2); gsub(/^[ \t]+|[ \t]+$/, "", v); print v; exit }
  ' "$1"
}
