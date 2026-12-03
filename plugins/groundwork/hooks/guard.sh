#!/usr/bin/env bash
# groundwork PreToolUse guard (Claude Code only; Codex ignores hooks/).
#
# Acts only while plans/.groundwork-active exists in the project. Then:
#   a. no valid approval of the active test plan -> block writes inside the project but outside plans/
#   b. block self-approval: adding "Status: approved", touching plans/.groundwork-approved, running approve.sh
#   c. valid approval -> block changes to the approved test plan and plan
#   d. no valid approval -> block rewriting or deleting plans/.groundwork-active
#   e. always -> block writing, moving or deleting anything in plans/.groundwork-log/ (the command log that
#      log.sh writes and check-evidence.sh reads); reading it is fine
# A block exits 2 with the reason on stderr, which Claude Code shows to the model.
#
# Bash commands are checked with a heuristic parser (redirections, tee, sed -i, cp/mv/rm, git checkout,
# inline interpreter code, ...). It is not airtight; the sha256 check on the approved files is the backstop.
# Dependency: jq (to read the hook's JSON input).

export LC_ALL=C
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
PLUGIN_ROOT="${CLAUDE_PLUGIN_ROOT:-$(dirname "$HERE")}"
APPROVE_SCRIPT="$PLUGIN_ROOT/hooks/approve.sh"

SEP=$'\x1f'   # separates simple commands in the token stream
OP=$'\x1d'    # prefixes redirection operators in the token stream

STOP_TEXT="STOP. Do not try to get around this block: no writing the file through Bash or another tool, no editing, moving or deleting plans/.groundwork-active or plans/.groundwork-approved, no running or copying the approve script. Tell the user what you were about to do and that groundwork blocked it, then wait for their answer."

block() {
  {
    printf 'groundwork blocked this tool call: %s\n\n%s\n' "$1" "$STOP_TEXT"
    if [ -n "$2" ]; then printf '\n%s\n' "$2"; fi
  } >&2
  exit 2
}

INPUT="$(cat)"

if ! command -v jq >/dev/null 2>&1; then
  if gw_find_root "$PWD" >/dev/null || { [ -n "$CLAUDE_PROJECT_DIR" ] && [ -f "$CLAUDE_PROJECT_DIR/plans/$GW_MARKER_NAME" ]; }; then
    block "jq is not installed, so groundwork cannot check tool calls while a groundwork chain is running (plans/.groundwork-active exists)." "Ask the user to install jq."
  fi
  exit 0
fi

jqr() { printf '%s' "$INPUT" | jq -r "$1" 2>/dev/null; }

TOOL="$(jqr '.tool_name // empty')"
CWD="$(jqr '.cwd // empty')"
[ -n "$CWD" ] || CWD="$PWD"
CWD="$(gw_norm "$CWD")"

case "$TOOL" in
  Edit|Write|MultiEdit|NotebookEdit|Bash) ;;
  *) exit 0 ;;
esac

ROOT="$(gw_find_root "$CWD")" || ROOT=""
if [ -z "$ROOT" ] && [ -n "$CLAUDE_PROJECT_DIR" ] && [ -f "$CLAUDE_PROJECT_DIR/plans/$GW_MARKER_NAME" ]; then
  ROOT="$(gw_norm "$CLAUDE_PROJECT_DIR")"
fi
[ -n "$ROOT" ] || exit 0   # no groundwork chain running: do nothing

PLANS="$ROOT/plans"
MARKER="$PLANS/$GW_MARKER_NAME"
APPROVED="$PLANS/$GW_APPROVED_NAME"
LOGDIR="$PLANS/$GW_LOG_NAME"

TP_REL="$(gw_field "$MARKER" test-plan)"
PLAN_REL="$(gw_field "$MARKER" plan)"
TP=""; PLAN=""
[ -n "$TP_REL" ] && TP="$(gw_resolve "$TP_REL" "$ROOT")"
[ -n "$PLAN_REL" ] && PLAN="$(gw_resolve "$PLAN_REL" "$ROOT")"

# ---- approval state -------------------------------------------------------
STATE="none"; DRIFT=""
if [ -z "$TP" ]; then
  STATE="nopaths"
elif [ -f "$APPROVED" ]; then
  A_TP="$(gw_field "$APPROVED" test-plan)"; A_TPH="$(gw_field "$APPROVED" test-plan-sha256)"
  A_PLAN="$(gw_field "$APPROVED" plan)"; A_PLANH="$(gw_field "$APPROVED" plan-sha256)"
  [ -n "$A_TP" ] && A_TP="$(gw_resolve "$A_TP" "$ROOT")"
  [ -n "$A_PLAN" ] && A_PLAN="$(gw_resolve "$A_PLAN" "$ROOT")"
  if [ "$A_TP" != "$TP" ] || { [ -n "$PLAN" ] && [ "$A_PLAN" != "$PLAN" ]; }; then
    STATE="none"
  elif [ ! -f "$TP" ] || [ "$(gw_sha256 "$TP")" != "$A_TPH" ]; then
    STATE="drift"; DRIFT="the test plan ${TP#"$ROOT"/}"
  elif [ -n "$A_PLAN" ] && { [ ! -f "$A_PLAN" ] || [ "$(gw_sha256 "$A_PLAN")" != "$A_PLANH" ]; }; then
    STATE="drift"; DRIFT="the plan ${A_PLAN#"$ROOT"/}"
  else
    STATE="valid"
  fi
fi
OK=0; [ "$STATE" = "valid" ] && OK=1

APPROVE_CMD="! bash \"$APPROVE_SCRIPT\" \"$TP\""
case "$STATE" in
  nopaths) HELP="plans/.groundwork-active does not name a test plan (expected a line 'test-plan: plans/<...>-test-plan.md'). Ask the user to fix the marker file." ;;
  drift) HELP="The approval is no longer valid: $DRIFT changed after the user approved it (its sha256 no longer matches plans/.groundwork-approved), so code changes are blocked again. Show the user what changed. Only the user can approve again, by running this command themselves (in Claude Code, typed into the prompt with the ! prefix; or in any terminal without the !):
  $APPROVE_CMD" ;;
  *) HELP="The test plan ${TP#"$ROOT"/} is not approved yet. Only the user can approve it, by running this command themselves (in Claude Code, typed into the prompt with the ! prefix; or in any terminal without the !):
  $APPROVE_CMD" ;;
esac
LOG_HELP="plans/$GW_LOG_NAME/ is the command log groundwork records after each Bash command; it is what makes a pass in the verification file count. Only groundwork's hook writes it. Read it if you need to, but never change it."
FROZEN_HELP="The plan and test plan were approved by the user and are now frozen; a change to them needs a correction plan (course-correct) that the user approves. Ask the user how to proceed."

# ---- helpers ----------------------------------------------------------------
under() { [ "$1" = "$2" ] || case "$1" in "$2"/*) return 0 ;; *) return 1 ;; esac; }

# hits KIND TARGET FILE: TARGET (a path or glob) is FILE; with KIND D also when TARGET is a folder holding FILE.
hits() {
  local k="$1" t="$2" f="$3"
  [ -n "$f" ] || return 1
  case "$t" in
    *[*?[]*)
      # shellcheck disable=SC2053
      [[ $f == $t ]] || { [ "$k" = D ] && [[ $f == $t/* ]]; } ;;
    *) [ "$f" = "$t" ] || { [ "$k" = D ] && under "$f" "$t"; } ;;
  esac
}

count_status() { printf '%s' "$1" | grep -oiE 'status[*_ ]*:[*_ ]*approved' | wc -l | tr -d ' '; }

# ---- Edit / Write / MultiEdit / NotebookEdit ---------------------------------
if [ "$TOOL" != "Bash" ]; then
  FP="$(jqr '.tool_input.file_path // .tool_input.notebook_path // empty')"
  [ -n "$FP" ] || exit 0
  P="$(gw_resolve "$FP" "$CWD")"

  [ "$P" = "$APPROVED" ] && block "plans/.groundwork-approved records the user's approval of the test plan. Only the approve script, run by the user, writes it." "$HELP"
  under "$P" "$LOGDIR" && block "${P#"$ROOT"/} is in the groundwork command log, which the agent never writes." "$LOG_HELP"

  if under "$P" "$PLANS"; then
    case "$TOOL" in
      Write) NEW="$(jqr '.tool_input.content // empty')"; OLD=""; [ -f "$P" ] && OLD="$(cat "$P")" ;;
      Edit) NEW="$(jqr '.tool_input.new_string // empty')"; OLD="$(jqr '.tool_input.old_string // empty')" ;;
      MultiEdit) NEW="$(jqr '[.tool_input.edits[]?.new_string] | join("\n")')"; OLD="$(jqr '[.tool_input.edits[]?.old_string] | join("\n")')" ;;
      *) NEW="$(jqr '.tool_input.new_source // empty')"; OLD="" ;;
    esac
    if [ "$(count_status "$NEW")" -gt "$(count_status "$OLD")" ]; then
      block "this edit adds a 'Status: approved' line. Only the user approves a test plan; the agent never writes that line." "$HELP"
    fi
  fi

  if [ $OK = 1 ] && { [ "$P" = "$TP" ] || [ "$P" = "$PLAN" ]; }; then
    block "${P#"$ROOT"/} is approved and frozen." "$FROZEN_HELP"
  fi
  if [ $OK = 0 ] && [ "$P" = "$MARKER" ]; then
    block "plans/.groundwork-active cannot be rewritten or removed while the test plan is not approved." "$HELP"
  fi
  if [ $OK = 0 ] && under "$P" "$ROOT" && ! under "$P" "$PLANS"; then
    block "${P#"$ROOT"/} is outside plans/, and no code or other project file may change until the user approves the test plan." "$HELP"
  fi
  exit 0
fi

# ---- Bash -------------------------------------------------------------------
CMD="$(jqr '.tool_input.command // empty')"
[ -n "$CMD" ] || exit 0

case "$CMD" in
  *"$GW_APPROVED_NAME"*) block "this command touches plans/.groundwork-approved, which records the user's approval. Only the approve script, run by the user, writes it." "$HELP" ;;
esac
if printf '%s' "$CMD" | grep -qE '(^|[^A-Za-z0-9_-])approve\.sh'; then
  block "this command runs or refers to groundwork's approve script. Only the user runs it." "$HELP"
fi

TARGETS=()      # absolute paths (maybe globs) the command writes, moves or deletes
UNKNOWN=""      # non-empty: the command writes somewhere we cannot work out
GITCLEAN=0      # the command runs git clean (can delete untracked or ignored groundwork files)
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

# A script stored in plans/ can be written before approval, so running one counts as an unchecked write.
script_check() {
  case "$1" in ''|-*) return ;; esac
  under "$(gw_resolve "$1" "$ACWD")" "$PLANS" && UNKNOWN="running a script from plans/ ($1)"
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
  case "$1" in */*) script_check "$1" ;; esac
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
        case "$1" in -*) ;; *) script=1; script_check "$1"; break ;; esac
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
      while [ $# -gt 0 ]; do
        case "$1" in
          -delete) UNKNOWN="find -delete" ;;
          -exec|-execdir|-ok|-okdir) if [ $# -gt 1 ] && is_write_cmd "$2"; then UNKNOWN="find $1 $2"; fi ;;
        esac
        shift
      done ;;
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
          *) script=1; script_check "$1"; break ;;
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
          case "${1:-push}" in list|show) ;; *) UNKNOWN="git stash" ;; esac ;;
        reset)
          case " $* " in *" --hard "*|*" --merge "*|*" --keep "*) UNKNOWN="git reset $*" ;; esac ;;
        clean) case " $* " in *" -n "*|*" --dry-run "*) ;; *) UNKNOWN="git clean"; GITCLEAN=1 ;; esac ;;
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

# self-approval through Bash: the Status line written into plans/, or by code we can't follow
if [ "$(count_status "$CMD")" -gt 0 ]; then
  sa=0; [ -n "$UNKNOWN" ] && sa=1
  for T in "${TARGETS[@]}"; do under "${T:1}" "$PLANS" && sa=1; done
  [ $sa = 1 ] && block "this command writes a 'Status: approved' line. Only the user approves a test plan; the agent never writes that line." "$HELP"
fi

# the command log: no write inside it, and no delete or replace of it or a folder holding it
case "$CMD" in
  *"$GW_LOG_NAME"*) [ -n "$UNKNOWN" ] && block "this command refers to plans/$GW_LOG_NAME and can change files in a way groundwork cannot check ($UNKNOWN)." "$LOG_HELP" ;;
esac
[ $GITCLEAN = 1 ] && block "git clean can delete plans/$GW_LOG_NAME (the command log) and the other groundwork files while a chain is running." "$LOG_HELP"
for KT in "${TARGETS[@]}"; do
  K="${KT:0:1}"; T="${KT:1}"
  LIT="${T%%[*?[]*}"
  if under "${LIT%/}" "$LOGDIR" || { [ "$K" = D ] && hits D "$T" "$LOGDIR"; }; then
    block "this command writes, moves or deletes ${T#"$ROOT"/}, which is (or holds) the groundwork command log." "$LOG_HELP"
  fi
done

for KT in "${TARGETS[@]}"; do
  K="${KT:0:1}"; T="${KT:1}"
  hits "$K" "$T" "$APPROVED" && block "this command writes, moves or deletes plans/.groundwork-approved (or the folder holding it), which records the user's approval." "$HELP"
  if [ $OK = 1 ] && { hits "$K" "$T" "$TP" || hits "$K" "$T" "$PLAN"; }; then
    block "this command would change the approved test plan or plan." "$FROZEN_HELP"
  fi
  if [ $OK = 0 ] && hits "$K" "$T" "$MARKER"; then
    block "this command would rewrite or remove plans/.groundwork-active while the test plan is not approved." "$HELP"
  fi
  LIT="${T%%[*?[]*}"
  if [ $OK = 0 ] && under "$LIT" "$ROOT" && ! under "$LIT" "$PLANS"; then
    block "this command writes ${T#"$ROOT"/}, which is outside plans/, and no code or other project file may change until the user approves the test plan." "$HELP"
  fi
done

if [ -n "$UNKNOWN" ] && [ $OK = 0 ]; then
  block "this command can change files in a way groundwork cannot check ($UNKNOWN), and the test plan is not approved yet. Before approval, only files in plans/ may change, through the file editing tools." "$HELP"
fi

exit 0
