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

SEP=$'\x1f'   # separates simple commands in the token stream
OP=$'\x1d'    # prefixes redirection operators in the token stream

block() {
  printf 'groundwork blocked this tool call: %s\n\n%s\n\n%s\n' "$1" \
    "STOP. Do not try to get around this block: no changing, moving or deleting the command log through Bash or another tool. Tell the user what you were about to do and that groundwork blocked it, then wait for their answer." \
    "plans/$GW_LOG_NAME/ is the command log groundwork records after each Bash command; it is what makes a pass in the verification file count. Only groundwork's hook writes it. Read it if you need to, but never change it." >&2
  exit 2
}

INPUT="$(cat)"

if ! command -v jq >/dev/null 2>&1; then
  # Without jq nothing is logged (log.sh needs it too); still refuse anything that names the log.
  case "$INPUT" in *"$GW_LOG_NAME"*) block "jq is not installed, so groundwork cannot check this tool call, and it refers to plans/$GW_LOG_NAME. Ask the user to install jq." ;; esac
  exit 0
fi

jqr() { printf '%s' "$INPUT" | jq -r "$1" 2>/dev/null; }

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

TARGETS=()      # KIND+absolute path (maybe a glob) the command writes (F) or deletes/replaces (D)
UNKNOWN=""      # non-empty: the command writes somewhere we cannot work out
WIPE=""         # non-empty: a git command that deletes untracked or ignored files (the log is one)
HD_BODY=""      # heredoc bodies seen (for interpreters fed through stdin)
ACWD="$CWD"     # working directory as cd commands in the command change it

# Tokenize $1 into TOKS: words, OP-prefixed redirection operators, and SEP between simple commands.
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
      elif [ "$c" = '\' ]; then i=$((i + 1)); w="$w${s:$i:1}"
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

# add_target KIND PATH. KIND F: the file itself is written. KIND D: the path and everything under it
# may be deleted or replaced (rm, mv source, git checkout/restore).
add_target() {
  local kind="$1" t="$2"
  t="${t//\$\{HOME\}/$HOME}"; t="${t//\$HOME/$HOME}"
  t="${t//\$\{PWD\}/$ACWD}"; t="${t//\$PWD/$ACWD}"
  t="${t//\$\{TMPDIR\}/${TMPDIR:-/tmp}}"; t="${t//\$TMPDIR/${TMPDIR:-/tmp}}"
  case "$t" in
    *'$'*|*'`'*) UNKNOWN="a write to a path built from a variable ($2)"; return ;;
    /dev/null|/dev/stdout|/dev/stderr|/dev/tty|/dev/fd/*) return ;;
    '') return ;;
  esac
  TARGETS+=("$kind$(gw_resolve "$t" "$ACWD")")
}

is_write_cmd() {
  case "${1##*/}" in
    rm|rmdir|unlink|shred|touch|truncate|mkdir|tee|mv|cp|install|ln|rsync|dd|sed|gsed|perl|patch) return 0 ;;
    *) return 1 ;;
  esac
}

WRITE_RE="open\\([^)]*,[[:space:]]*(mode[[:space:]]*=[[:space:]]*)?['\"][^'\"]*[wax+]|write_text|write_bytes|\\.write\\(|writeFile|appendFile|createWriteStream|unlink|rmSync|rmdir|rmtree|remove\\(|rename|copyfile|copy2|copytree|move\\(|truncate|os\\.system|subprocess|child_process|execSync|spawnSync|File\\.write|File\\.open|FileUtils|IO\\.write"

# Analyze one simple command (its words, already tokenized).
gw_simple() {
  local -a a args
  local n=$# i=0 w nxt
  a=("$@"); args=()
  while [ $i -lt $n ]; do
    w="${a[$i]}"
    case "$w" in
      "$OP>"|"$OP>>"|"$OP&>"|"$OP&>>")
        nxt="${a[$((i + 1))]}"
        case "$nxt" in "$OP"*) ;; *) [ $((i + 1)) -lt $n ] && add_target F "$nxt" ;; esac
        i=$((i + 2)); continue ;;
      "$OP>&")
        nxt="${a[$((i + 1))]}"
        if [ $((i + 1)) -lt $n ] && ! [[ $nxt =~ ^[0-9]*-?$ ]]; then add_target F "$nxt"; fi
        i=$((i + 2)); continue ;;
      "$OP<") i=$((i + 2)); continue ;;
      "$OP<<") i=$((i + 1)); continue ;;
    esac
    args+=("$w"); i=$((i + 1))
  done
  [ ${#args[@]} -gt 0 ] || return 0
  set -- "${args[@]}"

  # strip assignments, keywords and wrapper commands
  while [ $# -gt 0 ]; do
    case "$1" in
      '{'|'}'|'!'|if|then|else|elif|fi|do|done|while|until|esac) shift ;;
      sudo|doas|command|builtin|exec|nohup|time|nice|stdbuf|env)
        shift; while [ $# -gt 0 ] && [[ $1 == -* ]]; do shift; done ;;
      timeout) shift; while [ $# -gt 0 ] && [[ $1 == -* ]]; do shift; done; [ $# -gt 0 ] && shift ;;
      *) if [[ $1 =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; then shift; else break; fi ;;
    esac
  done
  [ $# -gt 0 ] || return 0
  local name="${1##*/}"; shift
  local -a pos; pos=()
  local x ddash=0 skipnext=0 inplace=0 hasexpr=0 code=""

  case "$name" in
    cd|pushd)
      if [ $# -gt 0 ] && [[ $1 != -* ]]; then
        case "$1" in *'$'*) ;; *) ACWD="$(gw_resolve "$1" "$ACWD")" ;; esac
      fi ;;
    bash|sh|zsh|dash|ksh)
      local script=0
      while [ $# -gt 0 ]; do
        if [[ $1 =~ ^-[A-Za-z]*c[A-Za-z]*$ ]] && [ $# -gt 1 ]; then gw_analyze "$2" "$ACWD"; script=1; break; fi
        case "$1" in -*) ;; *) script=1; break ;; esac
        shift
      done
      # fed through stdin (a heredoc): check the heredoc text as commands
      [ $script = 0 ] && [ -n "$HD_BODY" ] && gw_analyze "$HD_BODY" "$ACWD" ;;
    eval) gw_analyze "$*" "$ACWD" ;;
    xargs)
      while [ $# -gt 0 ]; do
        case "$1" in
          -I|-n|-P|-d|-L|-s|-E|-a) shift 2 ;;
          -*) shift ;;
          *) break ;;
        esac
      done
      if [ $# -gt 0 ] && is_write_cmd "$1"; then UNKNOWN="xargs $1"; fi ;;
    find)
      # the starting points, up to the first option or expression; each may lose anything under it
      while [ $# -gt 0 ]; do
        case "$1" in -*|'!'|'('|')') break ;; esac
        pos+=("$1"); shift
      done
      local wipe=0
      while [ $# -gt 0 ]; do
        case "$1" in
          -delete) wipe=1 ;;
          -exec|-execdir|-ok|-okdir) if [ $# -gt 1 ] && is_write_cmd "$2"; then wipe=1; fi ;;
        esac
        shift
      done
      if [ $wipe = 1 ]; then
        [ ${#pos[@]} -gt 0 ] || pos=(.)
        for x in "${pos[@]}"; do add_target D "$x"; done
      fi ;;
    rm|rmdir|unlink|shred|touch|mkdir|tee|truncate|mv|cp|install|ln|rsync)
      local tdir=""
      while [ $# -gt 0 ]; do
        if [ $skipnext = 1 ]; then skipnext=0; shift; continue; fi
        if [ $ddash = 0 ]; then
          case "$1" in
            --) ddash=1; shift; continue ;;
            -t|--target-directory) tdir="$2"; shift 2; continue ;;
            --target-directory=*) tdir="${1#*=}"; shift; continue ;;
            -s|-r|--size|--reference|-m|-o|-g|-S|--suffix|--mode|--owner|--group)
              case "$name" in truncate|install|mkdir) skipnext=1 ;; esac
              [ "$name" = mv ] && [ "$1" = -S ] && skipnext=1
              shift; continue ;;
            -?*) shift; continue ;;
          esac
        fi
        pos+=("$1"); shift
      done
      local dest="" np=${#pos[@]} j
      case "$name" in
        cp|install|ln|rsync|mv)
          if [ -z "$tdir" ] && [ $np -gt 0 ]; then
            dest="${pos[$((np - 1))]}"; np=$((np - 1))
            # several sources, or an existing directory: the files land inside it
            if [ $np -gt 1 ] || [ -d "$(gw_resolve "$dest" "$ACWD")" ] || [[ $dest == */ ]]; then tdir="$dest"; dest=""; fi
          fi
          for ((j = 0; j < np; j++)); do
            x="${pos[$j]}"
            [ "$name" = mv ] && add_target D "$x"
            [ -n "$tdir" ] && add_target F "${tdir%/}/${x##*/}"
          done
          [ -n "$dest" ] && add_target F "$dest"
          [ "$name" = rsync ] && case " ${args[*]} " in *" --delete"*) add_target D "${tdir:-$dest}" ;; esac ;;
        rm|rmdir|shred) for x in "${pos[@]}"; do add_target D "$x"; done ;;
        *) for x in "${pos[@]}"; do add_target F "$x"; done ;;
      esac ;;
    dd)
      for x in "$@"; do case "$x" in of=*) add_target F "${x#of=}" ;; esac; done ;;
    sed|gsed)
      while [ $# -gt 0 ]; do
        case "$1" in
          -e|-f|--expression|--file|-l) hasexpr=1; shift 2; continue ;;
          --expression=*|--file=*) hasexpr=1; shift; continue ;;
          --in-place*) inplace=1; shift; continue ;;
          -i) inplace=1; shift; [ $# -gt 0 ] && [ -z "$1" ] && shift; continue ;;
          -[A-Za-z]*) [[ $1 =~ ^-[A-Za-z]*i ]] && inplace=1; [[ $1 =~ ^-[A-Za-z]*[ef]$ ]] && { hasexpr=1; shift; }; shift; continue ;;
        esac
        pos+=("$1"); shift
      done
      if [ $inplace = 1 ]; then
        [ $hasexpr = 0 ] && [ ${#pos[@]} -gt 0 ] && pos=("${pos[@]:1}")
        for x in "${pos[@]}"; do add_target F "$x"; done
      fi ;;
    perl)
      while [ $# -gt 0 ]; do
        case "$1" in
          -e|-E) code="$code $2"; shift 2; continue ;;
          -[A-Za-z]*)
            [[ $1 =~ ^-[A-Za-z]*i ]] && inplace=1
            if [[ $1 =~ [eE]$ ]]; then code="$code $2"; shift; fi
            shift; continue ;;
        esac
        pos+=("$1"); shift
      done
      if [ $inplace = 1 ]; then
        for x in "${pos[@]}"; do add_target F "$x"; done
      elif [ -n "$code" ] && printf '%s' "$code" | grep -qE "$WRITE_RE"; then
        UNKNOWN="inline perl code that writes files"
      fi ;;
    python|python2|python3|python3.*|node|nodejs|ruby|php|bun|deno)
      local script=0
      while [ $# -gt 0 ]; do
        case "$1" in
          -c|-e|--eval|-p|--print|-r|eval) code="$code $2"; script=1; shift 2; continue ;;
          -) shift; continue ;;
          -*) shift; continue ;;
          *) script=1; break ;;
        esac
      done
      [ $script = 0 ] && code="$HD_BODY"
      if [ -n "$code" ] && printf '%s' "$code" | grep -qE "$WRITE_RE"; then
        UNKNOWN="inline $name code that writes files"
      fi ;;
    git)
      while [ $# -gt 0 ]; do
        case "$1" in
          -C) [ $# -gt 1 ] && ACWD="$(gw_resolve "$2" "$ACWD")"; shift 2 ;;
          -c|--git-dir|--work-tree) shift 2 ;;
          -*) shift ;;
          *) break ;;
        esac
      done
      [ $# -gt 0 ] || return 0
      local sub="$1"; shift
      case "$sub" in
        checkout|restore|rm|mv)
          local newbranch=0
          while [ $# -gt 0 ]; do
            if [ $ddash = 0 ]; then
              case "$1" in
                --) ddash=1; pos=(); shift; continue ;;
                -b|-B|--orphan) newbranch=1; shift 2; continue ;;
                -s|--source|-m) shift 2; continue ;;
                -*) shift; continue ;;
              esac
            fi
            pos+=("$1"); shift
          done
          if [ "$sub" = checkout ] && [ $newbranch = 1 ] && [ ${#pos[@]} -eq 0 ]; then return 0; fi
          for x in "${pos[@]}"; do add_target D "$x"; done ;;
        switch)
          case " $* " in *" -c "*|*" -C "*|*" --create "*) ;; *) UNKNOWN="git switch" ;; esac ;;
        stash)
          case " $* " in *" -u "*|*" -a "*|*" --include-untracked "*|*" --all "*) WIPE="git stash $*" ;; esac
          case "${1:-push}" in list|show) ;; *) UNKNOWN="git stash" ;; esac ;;
        reset)
          case " $* " in *" --hard "*|*" --merge "*|*" --keep "*) UNKNOWN="git reset $*" ;; esac ;;
        clean) case " $* " in *" -n "*|*" --dry-run "*) ;; *) UNKNOWN="git clean"; WIPE="git clean" ;; esac ;;
        apply|am|merge|rebase|pull|cherry-pick|revert) UNKNOWN="git $sub" ;;
      esac ;;
    patch) UNKNOWN="patch" ;;
  esac
}

DEPTH=0
gw_analyze() {
  [ $DEPTH -lt 4 ] || { UNKNOWN="deeply nested shell commands"; return; }
  DEPTH=$((DEPTH + 1))
  local saved="$ACWD"
  ACWD="$2"
  gw_tokenize "$1"
  local -a toks words
  toks=("${TOKS[@]}"); words=()
  local t
  for t in "${toks[@]}" "$SEP"; do
    if [ "$t" = "$SEP" ]; then
      [ ${#words[@]} -gt 0 ] && gw_simple "${words[@]}"
      words=()
    else
      words+=("$t")
    fi
  done
  ACWD="$saved"
  DEPTH=$((DEPTH - 1))
}


gw_analyze "$CMD" "$CWD"

if [ ${#LOGDIRS[@]} -gt 0 ] && [ -n "$WIPE" ]; then
  block "$WIPE can delete plans/$GW_LOG_NAME, the command log."
fi
case "$CMD" in
  *"$GW_LOG_NAME"*) [ -n "$UNKNOWN" ] && block "this command refers to plans/$GW_LOG_NAME and can change files in a way groundwork cannot check ($UNKNOWN)." ;;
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
