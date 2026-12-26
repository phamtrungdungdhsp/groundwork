# Shared helpers for the groundwork hooks (sourced, not run).
# Plain bash, compatible with bash 3.2 (macOS). No dependencies besides coreutils.

GW_MARKER_NAME=".groundwork-active"
GW_LOG_NAME=".groundwork-log"

# gw_posix PATH -> a Windows drive path (D:\a\b, D:/a/b) as Git Bash writes it (/d/a/b); others unchanged.
gw_posix() {
  local p="$1" drive
  case "$p" in
    [A-Za-z]:|[A-Za-z]:[\\/]*)
      drive="$(printf '%s' "${p%%:*}" | tr '[:upper:]' '[:lower:]')"
      p="/$drive${p#?:}"
      p="${p//\\//}" ;;
  esac
  # On Windows /tmp is a mount of a drive folder: both names mean one place, so the drive form becomes /tmp.
  if [ -n "$GW_TMP_WIN" ]; then
    case "$p" in "$GW_TMP_WIN"|"$GW_TMP_WIN"/*) p="/tmp${p#"$GW_TMP_WIN"}" ;; esac
  fi
  printf '%s' "$p"
}
GW_TMP_WIN=""
if command -v cygpath >/dev/null 2>&1; then
  GW_TMP_WIN="$(gw_posix "$(cygpath -m /tmp 2>/dev/null)")"; GW_TMP_WIN="${GW_TMP_WIN%/}"
fi

# gw_norm PATH -> lexically normalized absolute path (resolves . and .., no symlinks).
gw_norm() {
  local p out="" part rest
  p="$(gw_posix "$1")"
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
  local p base="$2"
  p="$(gw_posix "$1")"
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

SEP=$'\x1f'   # separates simple commands in the token stream
OP=$'\x1d'    # prefixes redirection operators in the token stream

# Tokenize $1 into TOKS (needs HD_BODY set by the caller; heredoc bodies are appended to it): words, OP-prefixed redirection operators, and SEP between simple commands.
gw_tokenize() {
  local s="$1" n=${#1} i=0 c nx nn w="" inw=0 q="" d
  local -a hd
  hd=()
  TOKS=()
  _flush() { if [ $inw = 1 ]; then TOKS+=("$w"); fi; w=""; inw=0; }
  _skip_heredocs() {
    local pos=$((i + 1)) rest line t dl
    for dl in "${hd[@]}"; do
      while [ $pos -lt $n ]; do
        rest="${s:$pos}"
        line="${rest%%$'\n'*}"
        if [ "$line" = "$rest" ]; then pos=$n; else pos=$((pos + ${#line} + 1)); fi
        t="${line%$'\r'}"; t="${t#"${t%%[! $'\t']*}"}"
        [ "$t" = "$dl" ] && break
        HD_BODY="$HD_BODY$line"$'\n'
      done
    done
    hd=()
    i=$((pos - 1))
  }
  while [ $i -lt $n ]; do
    c="${s:$i:1}"
    if [ -n "$q" ]; then
      if [ "$q" = "'" ]; then
        if [ "$c" = "'" ]; then q=""; else w="$w$c"; fi
      elif [ "$c" = '\' ]; then
        # as in Bash: only before $ ` " \ and a line break is the backslash an escape ("C:\a" keeps it)
        i=$((i + 1)); d="${s:$i:1}"
        case "$d" in '$'|'`'|'"'|'\') w="$w$d" ;; $'\n') ;; *) w="$w\\$d" ;; esac
      elif [ "$c" = '"' ]; then q=""
      else w="$w$c"; fi
      i=$((i + 1)); continue
    fi
    nx="${s:$((i + 1)):1}"
    case "$c" in
      '\') i=$((i + 1)); if [ "$nx" != $'\n' ]; then w="$w$nx"; inw=1; fi ;;
      "'"|'"') q="$c"; inw=1 ;;
      ' '|$'\t'|$'\r') _flush ;;
      $'\n') _flush; TOKS+=("$SEP"); [ ${#hd[@]} -gt 0 ] && _skip_heredocs ;;
      ';'|'|'|'('|')'|'`') _flush; TOKS+=("$SEP") ;;
      '&')
        if [ "$nx" = ">" ]; then
          _flush; i=$((i + 1))
          if [ "${s:$((i + 1)):1}" = ">" ]; then i=$((i + 1)); TOKS+=("$OP&>>"); else TOKS+=("$OP&>"); fi
        else _flush; TOKS+=("$SEP"); fi ;;
      '>')
        if [ $inw = 1 ] && [[ $w =~ ^[0-9]+$ ]]; then w=""; inw=0; else _flush; fi
        case "$nx" in
          '>') i=$((i + 1)); TOKS+=("$OP>>") ;;
          '|') i=$((i + 1)); TOKS+=("$OP>") ;;
          '&') i=$((i + 1)); TOKS+=("$OP>&") ;;
          '(') TOKS+=("$SEP") ;;
          *) TOKS+=("$OP>") ;;
        esac ;;
      '<')
        if [ $inw = 1 ] && [[ $w =~ ^[0-9]+$ ]]; then w=""; inw=0; else _flush; fi
        nn="${s:$((i + 2)):1}"
        if [ "$nx" = "<" ] && [ "$nn" = "<" ]; then
          i=$((i + 2)); TOKS+=("$OP<")
        elif [ "$nx" = "<" ]; then
          i=$((i + 2))
          [ "${s:$i:1}" = "-" ] && i=$((i + 1))
          while [ $i -lt $n ] && { [ "${s:$i:1}" = " " ] || [ "${s:$i:1}" = $'\t' ]; }; do i=$((i + 1)); done
          d=""
          while [ $i -lt $n ]; do
            c="${s:$i:1}"
            case "$c" in
              ' '|$'\t'|$'\n'|';'|'|'|'&'|'<'|'>'|'('|')') break ;;
              "'"|'"'|'\') ;;
              *) d="$d$c" ;;
            esac
            i=$((i + 1))
          done
          hd+=("$d"); TOKS+=("$OP<<")
          continue
        elif [ "$nx" = "(" ]; then TOKS+=("$SEP")
        elif [ "$nx" = "&" ]; then i=$((i + 1))
        else TOKS+=("$OP<"); fi ;;
      '#')
        if [ $inw = 0 ]; then
          while [ $((i + 1)) -lt $n ] && [ "${s:$((i + 1)):1}" != $'\n' ]; do i=$((i + 1)); done
        else w="$w#"; fi ;;
      '$') if [ "$nx" != "(" ]; then w="$w$c"; inw=1; fi ;;
      *) w="$w$c"; inw=1 ;;
    esac
    i=$((i + 1))
  done
  _flush
}
