#!/usr/bin/env bash
# groundwork role limits (Claude Code only; Codex ignores hooks/).
#
# PreToolUse hook on Edit / Write / MultiEdit / NotebookEdit / Bash / Agent. Turns the rules the agents
# are given into blocks (exit 2, with the reason on stderr, which Claude Code shows to the model):
#
#   1. ba and tech-lead are read-only: no file tool, and Bash runs only read-only commands (an allow list).
#   2. No subagent changes the plan or the test plan named in plans/.groundwork-active. Only the main
#      session (the coordinator) does.
#   3. tester changes no code: its file tools write only under plans/, role-play-reports/ or a temp
#      folder, and its Bash commands may not change a git-tracked file or rewrite the working tree.
#   4. At most GROUNDWORK_MAX_VERIFY (default 4: the first run and three fix rounds) tester runs per plan.
#      The next one is blocked, so the coordinator stops and reports to the user.
#   6. plans/.groundwork-active is not deleted before the plan's report (-report.md) exists.
# (5, the turn limit of the dev agent, is maxTurns in agents/dev.md.)
#
# The agent is known from the hook input (agent_id, agent_type); the main session has neither.
# Bash is checked with the heuristic parser in analyze.sh, which is not airtight.
# Set GROUNDWORK_ROLE_LIMITS=0 to turn all of it off. Dependency: jq (without it this hook does nothing).

export LC_ALL=C
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
# shellcheck source=analyze.sh
. "$HERE/analyze.sh"

[ "${GROUNDWORK_ROLE_LIMITS:-1}" = "0" ] && exit 0
command -v jq >/dev/null 2>&1 || exit 0
INPUT="$(cat)"
jqr() { printf '%s' "$INPUT" | jq -r "$1" 2>/dev/null | tr -d '\r'; }

block() { # block WHAT WHAT-TO-DO-INSTEAD
  printf 'groundwork blocked this tool call: %s\n\n%s Do not look for another way to do it.\n' "$1" "$2" >&2
  exit 2
}

TOOL="$(jqr '.tool_name // empty')"
CWD="$(jqr '.cwd // empty')"
[ -n "$CWD" ] || CWD="$PWD"
CWD="$(gw_norm "$CWD")"
AGENT_ID="$(jqr '.agent_id // empty')"
ROLE="$(jqr '.agent_type // empty')"
ROLE="${ROLE#groundwork:}"
case "$ROLE" in ba|tech-lead|dev|tester) ;; *) ROLE="" ;; esac

# The active work, if any: the marker, the plan and test plan it names, and the plan's report.
ROOT="$(gw_find_root "$CWD")" || ROOT=""
if [ -z "$ROOT" ] && [ -n "$CLAUDE_PROJECT_DIR" ] && [ -f "$CLAUDE_PROJECT_DIR/plans/$GW_MARKER_NAME" ]; then
  ROOT="$(gw_norm "$CLAUDE_PROJECT_DIR")"
fi
MARKER=""; PLAN_REL=""; PLAN=""; TP=""; REPORT=""
if [ -n "$ROOT" ]; then
  MARKER="$ROOT/plans/$GW_MARKER_NAME"
  PLAN_REL="$(gw_field "$MARKER" plan)"
  [ -n "$PLAN_REL" ] && PLAN="$(gw_resolve "$PLAN_REL" "$ROOT")" && REPORT="${PLAN%.md}-report.md"
  TP_REL="$(gw_field "$MARKER" test-plan)"
  [ -n "$TP_REL" ] && TP="$(gw_resolve "$TP_REL" "$ROOT")"
fi

TMPS=("/tmp" "/var/tmp")
[ -n "$TMPDIR" ] && TMPS+=("$(gw_norm "$TMPDIR")")
# On Windows /tmp is a mount: the file tools name the same folder by its drive path.
command -v cygpath >/dev/null 2>&1 && TMPS+=("$(gw_norm "$(cygpath -m /tmp)")")
in_tmp() { # in_tmp ABSOLUTE-PATH
  local t
  for t in "${TMPS[@]}"; do
    [ "$1" = "$t" ] && return 0
    case "$1" in "$t"/*) return 0 ;; esac
  done
  return 1
}
under() { [ "$1" = "$2" ] || case "$1" in "$2"/*) return 0 ;; *) return 1 ;; esac; }
# hits TARGET FILE: the (maybe glob) TARGET is FILE, or with KIND D holds it.
hits() {
  local t="$1" f="$2" kind="$3"
  [ -n "$f" ] || return 1
  case "$t" in
    *[*?[]*)
      # shellcheck disable=SC2053
      [[ $f == $t ]] && return 0
      # shellcheck disable=SC2053
      [ "$kind" = D ] && [[ $f == $t/* ]] && return 0
      return 1 ;;
  esac
  [ "$t" = "$f" ] && return 0
  [ "$kind" = D ] && under "$f" "$t" && return 0
  return 1
}
tester_may_write() { # a path the tester's file tools may write
  in_tmp "$1" && return 0
  case "$1" in */plans/*|*/role-play-reports/*) return 0 ;; esac
  return 1
}

READ_ONLY_MSG="You are read-only on this work: read with Read, Grep, Glob and read-only shell commands (cat, head, tail, ls, wc, grep, rg, find, sort, uniq, cut, jq, sed without -i, git log / show / diff / status / blame / ls-files / grep, npm ls / view / why, docker ps / logs / inspect, psql -c with a plain SELECT, curl with GET). If you need the result of something else, say so under Not checked in your report."
PLAN_MSG="Only the coordinator changes the plan and the test plan. If one of them looks wrong or is missing something, stop and report it to the agent that called you, with what you saw."
TESTER_MSG="The tester checks the work and records results; it never changes code, tests or tracked files. Record what you observed as the result of the case, write only the verification file or the role-play report, and report back."

case "$TOOL" in
  Edit|Write|MultiEdit|NotebookEdit)
    FP="$(jqr '.tool_input.file_path // .tool_input.notebook_path // empty')"
    [ -n "$FP" ] || exit 0
    P="$(gw_resolve "$FP" "$CWD")"
    case "$ROLE" in ba|tech-lead) block "the $ROLE agent does not write files ($P)." "$READ_ONLY_MSG" ;; esac
    if [ -n "$AGENT_ID" ] && { [ "$P" = "$PLAN" ] || [ "$P" = "$TP" ]; }; then
      block "$P is the plan or test plan of the active work, and an agent does not change it." "$PLAN_MSG"
    fi
    if [ "$ROLE" = tester ] && ! tester_may_write "$P"; then
      block "the tester agent writes only under plans/ or role-play-reports/, not $P." "$TESTER_MSG"
    fi
    exit 0 ;;

  Agent|Task)
    ST="$(jqr '.tool_input.subagent_type // empty')"
    [ "${ST#groundwork:}" = tester ] && [ -n "$PLAN_REL" ] || exit 0
    # a role-play run is not a verification round
    printf '%s' "$(jqr '.tool_input.prompt // empty')" | grep -qiE 'role-?play' && exit 0
    MAX="${GROUNDWORK_MAX_VERIFY:-4}"
    RUNS="$ROOT/plans/$GW_LOG_NAME/.tester-runs"
    N=0
    [ -f "$RUNS" ] && N="$(grep -cF -- "$PLAN_REL"$'\t' "$RUNS" 2>/dev/null)"
    N="${N:-0}"
    if [ "$N" -ge "$MAX" ]; then
      block "the tester has already run $N times for $PLAN_REL (the limit is $MAX: the first verification and the fix rounds)." "This is a hard stop: stop the run and report to the user what is still failing, what was tried and ruled out, the exact error, what is done and safe so far, and what you recommend. Leave plans/$GW_MARKER_NAME in place. The user can allow more runs by deleting plans/$GW_LOG_NAME/.tester-runs themselves."
    fi
    mkdir -p "$ROOT/plans/$GW_LOG_NAME" 2>/dev/null
    printf '%s\t%s\n' "$PLAN_REL" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$RUNS" 2>/dev/null
    exit 0 ;;

  Bash) ;;
  *) exit 0 ;;
esac

CMD="$(jqr '.tool_input.command // empty')"
[ -n "$CMD" ] || exit 0
# Nothing to enforce: the main session or an unknown agent, with no active work.
[ -z "$ROLE" ] && [ ! -f "$MARKER" ] && exit 0

# ---- 1. ba and tech-lead: an allow list of read-only commands ----
RO_BAD=""
ro_bad() { [ -n "$RO_BAD" ] || RO_BAD="$1"; }
ro_redirect() { # a redirection target: /dev/null, a descriptor or a temp file
  local t="$1"
  case "$t" in /dev/null|/dev/stdout|/dev/stderr) return ;; esac
  [[ $t =~ ^[0-9]*-?$ ]] && return
  case "$t" in *'$'*) ro_bad "a redirection into $t"; return ;; esac
  in_tmp "$(gw_resolve "$t" "$CWD")" || ro_bad "a redirection into $t"
}
ro_method() { case "$1" in GET|get|HEAD|head) ;; *) ro_bad "curl with method ${1:-?}" ;; esac; }
ro_sql() { # a query, not a statement that changes data or schema, and no psql command that reads or writes files
  if printf '%s' "$1" | grep -qiwE 'insert|update|delete|drop|alter|truncate|create|grant|revoke|merge|copy|refresh|reindex|vacuum|cluster|lock|call|nextval|setval'; then
    ro_bad "psql with a statement that is not a plain query"
  fi
  case "$1" in *'\copy'*|*'\i'*|*'\o'*|*'\w'*|*'\!'*|*'\g '*) ro_bad "psql with a command that reads or writes files" ;; esac
}
ro_simple() {
  local -a a all
  local w i=0 n=$#
  all=("$@"); a=()
  while [ $i -lt $n ]; do
    w="${all[$i]}"
    case "$w" in
      "$OP>"|"$OP>>"|"$OP&>"|"$OP&>>"|"$OP>&") [ $((i + 1)) -lt $n ] && ro_redirect "${all[$((i + 1))]}"; i=$((i + 2)); continue ;;
      "$OP<") i=$((i + 2)); continue ;;
      "$OP<<") i=$((i + 1)); continue ;;
    esac
    a+=("$w"); i=$((i + 1))
  done
  [ ${#a[@]} -gt 0 ] || return 0
  set -- "${a[@]}"
  while [ $# -gt 0 ]; do
    case "$1" in
      '{'|'}'|'!'|if|then|else|elif|fi|do|done|while|until|esac) shift ;;
      command|builtin|time|nice|env|stdbuf)
        shift; while [ $# -gt 0 ] && [[ $1 == -* ]]; do shift; done ;;
      timeout) shift; while [ $# -gt 0 ] && [[ $1 == -* ]]; do shift; done; [ $# -gt 0 ] && shift ;;
      *) if [[ $1 =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; then shift; else break; fi ;;
    esac
  done
  [ $# -gt 0 ] || return 0
  local name="${1##*/}"; shift
  local x sub
  case "$name" in
    cd|pushd|popd|true|false|echo|printf|pwd|test|'['|'[['|']]'|cat|head|tail|ls|wc|grep|egrep|fgrep|rg|ag|fd|jq|yq) ;;
    sort|uniq|cut|tr|nl|column|diff|comm|cmp|file|stat|du|df|tree|basename|dirname|realpath|readlink|date) ;;
    which|type|whoami|hostname|uname|id|printenv|less|more|strings|od|xxd|hexdump|md5sum|sha1sum|sha256sum) ;;
    seq|sleep|tac|rev|fold|expand|paste|join|for|in|case|local|export|read|return|break|continue|wait|set) ;;
    find)
      while [ $# -gt 0 ]; do
        case "$1" in
          -delete|-fprint*|-fls) ro_bad "find $1" ;;
          -exec|-execdir|-ok|-okdir)
            case "${2##*/}" in cat|head|tail|ls|wc|grep|egrep|fgrep|rg|file|stat|basename|dirname) ;; *) ro_bad "find $1 ${2:-}" ;; esac ;;
        esac
        shift
      done ;;
    sed|gsed)
      for x in "$@"; do
        case "$x" in --in-place*) ro_bad "sed --in-place" ;; --*) ;; -*) [[ $x =~ ^-[A-Za-z]*i ]] && ro_bad "sed -i" ;; esac
      done ;;
    awk|gawk|mawk)
      x="$*"
      case "$x" in *'system('*|*'inplace'*) ro_bad "awk that runs commands or edits in place" ;; esac
      printf '%s' "$x" | grep -qE 'printf?[^;}]*>' && ro_bad "awk that writes to a file" ;;
    xargs)
      while [ $# -gt 0 ]; do
        case "$1" in -I|-n|-P|-d|-L|-s|-E|-a) shift 2 ;; -*) shift ;; *) break ;; esac
      done
      [ $# -gt 0 ] && ro_simple "$@" ;;
    git)
      while [ $# -gt 0 ]; do
        case "$1" in -C|-c) shift 2 ;; --no-pager) shift ;; *) break ;; esac
      done
      [ $# -gt 0 ] || return 0
      sub="$1"; shift
      for x in "$@"; do case "$x" in --output*|--exec*|--upload-pack*) ro_bad "git $sub $x" ;; esac; done
      case "$sub" in
        log|show|diff|status|blame|ls-files|ls-tree|grep|rev-parse|rev-list|cat-file|shortlog|describe|merge-base|for-each-ref|name-rev|whatchanged|version) ;;
        branch|tag)
          for x in "$@"; do
            case "$x" in -l|--list|-a|-r|-v|-vv|--all|--remotes|--contains|--merged|--no-merged|--sort=*|--format=*|--points-at) ;; *) ro_bad "git $sub $x" ;; esac
          done ;;
        remote) case "${1:-}" in ''|-v|show|get-url) ;; *) ro_bad "git remote $1" ;; esac ;;
        stash) case "${1:-}" in list|show) ;; *) ro_bad "git stash" ;; esac ;;
        config) case "${1:-}" in --get|--get-all|--list|-l) ;; *) ro_bad "git config" ;; esac ;;
        *) ro_bad "git $sub" ;;
      esac ;;
    npm|pnpm|yarn)
      case "${1:-}" in
        ls|list|ll|la|view|info|show|outdated|why|explain|root|prefix|bin|-v|--version) ;;
        config) case "${2:-}" in get|list|ls) ;; *) ro_bad "$name config ${2:-}" ;; esac ;;
        *) ro_bad "$name ${1:-}" ;;
      esac ;;
    docker|podman)
      sub="${1:-}"
      [ "$sub" = compose ] && sub="compose ${2:-}"
      case "$sub" in
        ps|images|logs|inspect|version|info|top|port|diff|history|'compose ps'|'compose logs'|'compose config'|'compose ls'|'compose images'|'compose top'|'compose version') ;;
        container|image|network|volume)
          case "${2:-}" in ls|list|inspect) ;; *) ro_bad "$name $sub ${2:-}" ;; esac ;;
        *) ro_bad "$name $sub" ;;
      esac ;;
    psql)
      # queries only: no script file, no output file, and no statement that changes data or schema
      x=0
      while [ $# -gt 0 ]; do
        case "$1" in
          -c|--command) x=1; ro_sql "${2:-}"; shift ;;
          --command=*) x=1; ro_sql "${1#*=}" ;;
          -f|--file|--file=*|-o|--output|--output=*|-L|--log-file|--log-file=*) ro_bad "psql $1" ;;
          -l|--list|--version|-V|--help) x=1 ;;
        esac
        shift
      done
      [ $x = 1 ] || ro_bad "psql without -c (give the query with -c)" ;;
    curl)
      # GET or HEAD only, with nothing sent and nothing saved outside a temp folder
      while [ $# -gt 0 ]; do
        case "$1" in
          --request) ro_method "${2:-}"; shift ;;
          --request=*) ro_method "${1#*=}" ;;
          --output) ro_redirect "${2:-}"; shift ;;
          --output=*) ro_redirect "${1#*=}" ;;
          --data*|--form*|--json*|--upload-file*|--config*|--remote-name*|--output-dir*|--create-dirs|--cookie-jar*|--dump-header*|--trace*|--hsts*|--alt-svc*|--libcurl*|--etag-save*|--stderr*)
            ro_bad "curl ${1%%=*}" ;;
          --*) ;;
          -*)
            if [[ $1 =~ ^-[A-Za-z]*X(.*)$ ]]; then
              if [ -n "${BASH_REMATCH[1]}" ]; then ro_method "${BASH_REMATCH[1]}"; else ro_method "${2:-}"; shift; fi
            elif [[ $1 =~ ^-[A-Za-z]*[dFTOKcD] ]]; then
              ro_bad "curl $1"
            elif [[ $1 =~ ^-[A-Za-z]*o$ ]]; then
              ro_redirect "${2:-}"; shift
            elif [[ $1 =~ ^-[A-Za-z]*o(.+)$ ]]; then
              ro_redirect "${BASH_REMATCH[1]}"
            fi ;;
        esac
        shift
      done ;;
    gh)
      case "${1:-} ${2:-}" in
        'pr view'|'pr list'|'pr diff'|'pr checks'|'pr status'|'issue view'|'issue list'|'repo view'|'run view'|'run list') ;;
        *) ro_bad "gh ${1:-} ${2:-}" ;;
      esac ;;
    *) ro_bad "$name" ;;
  esac
}
ro_check() {
  local -a toks words
  local t
  HD_BODY=""
  gw_tokenize "$1"
  toks=("${TOKS[@]}"); words=()
  for t in "${toks[@]}" "$SEP"; do
    if [ "$t" = "$SEP" ]; then
      [ ${#words[@]} -gt 0 ] && ro_simple "${words[@]}"
      words=()
    else
      words+=("$t")
    fi
  done
}
case "$ROLE" in
  ba|tech-lead)
    ro_check "$CMD"
    [ -n "$RO_BAD" ] && block "the $ROLE agent runs only read-only commands, and this one has: $RO_BAD." "$READ_ONLY_MSG"
    exit 0 ;;
esac

# ---- what the command writes ----
gw_analysis_init "$CWD"
gw_analyze "$CMD" "$CWD"

# 6. The marker stays until the report exists.
if [ -f "$MARKER" ] && [ -n "$REPORT" ] && [ ! -f "$REPORT" ]; then
  for KT in "${TARGETS[@]}"; do
    [ "${KT:0:1}" = D ] || continue
    if hits "${KT:1}" "$MARKER" D; then
      block "this command deletes plans/$GW_MARKER_NAME, but the report ${REPORT#"$ROOT"/} does not exist yet." "The marker is deleted only after the report is written. If the work is finished, write the report first. If you stopped early, leave the marker in place and report to the user; they can delete it themselves."
    fi
  done
fi

# 2. No subagent changes the plan or the test plan of the active work.
if [ -n "$AGENT_ID" ] && [ -n "$PLAN" ]; then
  for KT in "${TARGETS[@]}"; do
    for F in "$PLAN" "$TP"; do
      hits "${KT:1}" "$F" "${KT:0:1}" && block "this command writes, moves or deletes $F, the plan or test plan of the active work." "$PLAN_MSG"
    done
  done
  if [ -n "$UNKNOWN$INLINE" ]; then
    for F in "$PLAN" "$TP"; do
      [ -n "$F" ] || continue
      case "$CMD" in *"${F##*/}"*) block "this command names ${F##*/} and can change files in a way groundwork cannot check." "$PLAN_MSG" ;; esac
    done
  fi
fi

# 3. The tester changes no tracked file.
if [ "$ROLE" = tester ]; then
  case "$UNKNOWN" in
    git\ *|patch*) block "the tester agent does not rewrite the working tree ($UNKNOWN)." "$TESTER_MSG" ;;
  esac
  for KT in "${TARGETS[@]}"; do
    K="${KT:0:1}"; T="${KT:1}"
    LIT="${T%%[*?[]*}"
    tester_may_write "$LIT" && continue
    D="$LIT"; [ -d "$D" ] || D="$(dirname "$LIT")"
    [ -d "$D" ] || continue
    if [ -n "$(git -C "$D" ls-files -- "$T" 2>/dev/null | head -1)" ]; then
      block "this command writes, moves or deletes $T, which is tracked by git." "$TESTER_MSG"
    fi
  done
fi

exit 0
