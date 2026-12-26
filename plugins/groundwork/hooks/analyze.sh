# Shared Bash command analysis for the groundwork hooks (sourced after lib.sh, not run).
#
# gw_analysis_init CWD, then gw_analyze COMMAND CWD, fills:
#   TARGETS  KIND+absolute path (maybe a glob) the command writes (F) or deletes/replaces (D)
#   UNKNOWN  non-empty: the command writes somewhere that cannot be worked out
#   WIPE     non-empty: a git command that deletes untracked or ignored files
#   INLINE   inline interpreter code that writes files (perl -e, python -c, a heredoc, ...)
# A heuristic parser (redirections, tee, sed -i, cp/mv/rm, git, inline code, ...), not airtight.

gw_analysis_init() {
  TARGETS=()
  UNKNOWN=""
  WIPE=""
  HD_BODY=""      # heredoc bodies seen (for interpreters fed through stdin)
  INLINE=""
  ACWD="$1"       # working directory as cd commands in the command change it
  DEPTH=0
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
        INLINE="$INLINE"$'\n'"$code"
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
        INLINE="$INLINE"$'\n'"$code"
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
          # these touch tracked files only, and the log is untracked: block only paths inside the log
          for x in "${pos[@]}"; do add_target F "$x"; done ;;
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

