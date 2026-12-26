#!/usr/bin/env bash
# groundwork PreToolUse permissions (Claude Code only; Codex ignores hooks/).
#
# Saves permission prompts for routine steps, and blocks pushes to protected branches:
#   - blocks (exit 2) a git push whose target is a protected branch: main, dev, staging by default,
#     or the space-separated list in GROUNDWORK_PROTECTED_BRANCHES. --all and --mirror count as protected.
#   - allows without a prompt a Bash command made only of: git add / commit / status / diff / log / show /
#     fetch / rev-parse / push to another branch, gh pr create / view / list / status / checks / diff,
#     and read-only commands (cat, head, tail, ls, wc, grep, ...) on files in a temp folder or on stdin.
#     Every simple command in it (across ;, &&, ||, |) must be one of these, with no redirection other
#     than to /dev/null or between descriptors, no command substitution (except the usual
#     "$(cat <<'EOF' ... EOF)" commit message) and no backquotes.
#   - allows Read, Grep and Glob on a path in a temp folder (/tmp, /var/tmp, $TMPDIR).
# Anything else gets no decision from this hook, so Claude Code's normal permission rules apply.
# Set GROUNDWORK_AUTO_ALLOW=0 to keep the push block but turn the allowing off.
# Dependency: jq.

export LC_ALL=C
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

command -v jq >/dev/null 2>&1 || exit 0
INPUT="$(cat)"
jqr() { printf '%s' "$INPUT" | jq -r "$1" 2>/dev/null | tr -d '\r'; }

PROTECTED="${GROUNDWORK_PROTECTED_BRANCHES:-main dev staging}"
AUTO="${GROUNDWORK_AUTO_ALLOW:-1}"

allow() {
  [ "$AUTO" = 0 ] && exit 0
  jq -nc --arg r "groundwork: $1" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse", permissionDecision:"allow", permissionDecisionReason:$r}}'
  exit 0
}
block() {
  printf 'groundwork blocked this tool call: %s\n\n%s\n' "$1" \
    "Pushing to a protected branch ($PROTECTED) is for the user to do. Push to a feature branch and open a pull request instead, or stop and tell the user what you were about to push." >&2
  exit 2
}

TOOL="$(jqr '.tool_name // empty')"
CWD="$(jqr '.cwd // empty')"
[ -n "$CWD" ] || CWD="$PWD"
CWD="$(gw_norm "$CWD")"

TMPS=("/tmp" "/var/tmp")
[ -n "$TMPDIR" ] && TMPS+=("$(gw_norm "$TMPDIR")")
# On Windows /tmp is a mount: the file tools name the same folder by its drive path.
command -v cygpath >/dev/null 2>&1 && TMPS+=("$(gw_norm "$(cygpath -m /tmp)")")
in_tmp() {
  local p t
  p="$(gw_resolve "$1" "$ACWD")"
  for t in "${TMPS[@]}"; do
    [ "$p" = "$t" ] && return 0
    case "$p" in "$t"/*) return 0 ;; esac
  done
  return 1
}
ACWD="$CWD"

case "$TOOL" in
  Read|Grep|Glob)
    P="$(jqr '.tool_input.file_path // .tool_input.path // empty')"
    [ -n "$P" ] && in_tmp "$P" && allow "$TOOL in a temp folder"
    exit 0 ;;
  Bash) ;;
  *) exit 0 ;;
esac

CMD="$(jqr '.tool_input.command // empty')"
[ -n "$CMD" ] || exit 0

is_protected() { case " $PROTECTED " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }

# The branch a refspec-less push goes to: the push upstream, or else the current branch.
push_default() {
  local b
  b="$(git -C "$ACWD" rev-parse --abbrev-ref --symbolic-full-name '@{push}' 2>/dev/null)"
  if [ -n "$b" ]; then printf '%s' "${b#*/}"; return; fi
  git -C "$ACWD" rev-parse --abbrev-ref HEAD 2>/dev/null
}

# The commit-message idiom: $(cat <<'EOF' ... EOF) with a quoted delimiter that closes it only once.
safe_subst() {
  local w="$1" first d line n=0 last=""
  case "$w" in *'`'*) return 1 ;; esac
  case "$w" in *'$('*) ;; *) return 0 ;; esac
  case "$w" in *'$('*'$('*) return 1 ;; esac
  # allow text before the substitution (e.g. a title line), none after it
  w="${w#*\$(}"
  first="${w%%$'\n'*}"
  [[ $first =~ ^cat[[:space:]]+\<\<-?[[:space:]]*[\'\"]([A-Za-z_][A-Za-z0-9_]*)[\'\"][[:space:]]*$ ]] || return 1
  d="${BASH_REMATCH[1]}"
  w="${w#*$'\n'}"
  while IFS= read -r line; do
    last="$line"
    t="${line#"${line%%[! $'\t']*}"}"
    [ "$t" = "$d" ] && n=$((n + 1))
    case "$t" in "$d)"*) n=$((n + 1)); last=")" ;; esac
  done <<< "$w"
  [ $n -eq 1 ] || return 1
  [[ $last =~ ^[[:space:]]*\)[[:space:]]*$ ]] || [[ $last =~ ^[[:space:]]*$d\)[[:space:]]*$ ]]
}

OK=1          # stays 1 while every simple command is on the allow list
PUSHED=""     # branches pushed to, for the reason text

# check_push ARGS...: block a push to a protected branch; record the target branches.
check_push() {
  local -a pos; pos=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --all|--mirror) block "git push $1 pushes every branch, including the protected ones ($PROTECTED)." ;;
      -o|--push-option) shift 2; continue ;;
      --repo*|--receive-pack*|--exec*) OK=0; shift; continue ;;
      --delete|-d) OK=0; shift; continue ;;
      -*) shift; continue ;;
    esac
    pos+=("$1"); shift
  done
  local -a specs; specs=()
  [ ${#pos[@]} -gt 1 ] && specs=("${pos[@]:1}")
  if [ ${#specs[@]} -eq 0 ]; then
    local b; b="$(push_default)"
    if [ -z "$b" ] || [ "$b" = HEAD ]; then OK=0; return; fi
    specs=("$b")
  fi
  local s dst
  for s in "${specs[@]}"; do
    s="${s#+}"
    case "$s" in *'$'*) OK=0; continue ;; esac
    case "$s" in *:*) dst="${s#*:}" ;; *) dst="$s" ;; esac
    [ -z "$dst" ] && { OK=0; continue; }
    [ "$dst" = HEAD ] && dst="$(git -C "$ACWD" rev-parse --abbrev-ref HEAD 2>/dev/null)"
    dst="${dst#refs/heads/}"
    is_protected "$dst" && block "this command pushes to $dst, a protected branch."
    PUSHED="$PUSHED $dst"
  done
}

# Read-only commands: every argument that isn't an option must be a temp path (grep: after the pattern).
check_read() {
  local name="$1"; shift
  local patt=0 x
  case "$name" in grep|egrep|fgrep|rg) patt=1 ;; esac
  for x in "$@"; do
    case "$x" in -*) continue ;; esac
    if [ $patt = 1 ]; then patt=0; continue; fi
    in_tmp "$x" || { OK=0; return; }
  done
}

simple() {
  local -a a; a=()
  local w nxt i=0 n=$#
  local -a all; all=("$@")
  while [ $i -lt $n ]; do
    w="${all[$i]}"
    case "$w" in
      "$OP>"|"$OP>>"|"$OP&>"|"$OP&>>")
        nxt="${all[$((i + 1))]}"
        [ "$nxt" = /dev/null ] || OK=0
        i=$((i + 2)); continue ;;
      "$OP>&") i=$((i + 2)); continue ;;
      "$OP<")
        nxt="${all[$((i + 1))]}"
        in_tmp "$nxt" || OK=0
        i=$((i + 2)); continue ;;
      "$OP<<") OK=0; i=$((i + 1)); continue ;;
    esac
    safe_subst "$w" || OK=0
    a+=("$w"); i=$((i + 1))
  done
  [ ${#a[@]} -gt 0 ] || return 0
  set -- "${a[@]}"
  local name="$1"; shift
  case "$name" in
    cd) [ $# -gt 0 ] && case "$1" in *'$'*) OK=0 ;; *) ACWD="$(gw_resolve "$1" "$ACWD")" ;; esac ;;
    true|echo|pwd) ;;
    cat|head|tail|ls|wc|grep|egrep|fgrep|rg|jq) check_read "$name" "$@" ;;
    bash|sh|zsh|dash)
      # check pushes inside -c code, but never allow a nested shell
      OK=0
      while [ $# -gt 0 ]; do
        if [[ $1 =~ ^-[A-Za-z]*c[A-Za-z]*$ ]] && [ $# -gt 1 ]; then analyze "$2"; OK=0; break; fi
        shift
      done ;;
    eval) analyze "$*"; OK=0 ;;
    git)
      while [ $# -gt 0 ]; do
        case "$1" in
          -C) [ $# -gt 1 ] && ACWD="$(gw_resolve "$2" "$ACWD")"; shift 2 ;;
          --no-pager) shift ;;
          *) break ;;
        esac
      done
      [ $# -gt 0 ] || { OK=0; return; }
      local sub="$1"; shift
      case "$sub" in
        push) check_push "$@" ;;
        add|commit|status|diff|log|show|fetch|rev-parse)
          for w in "$@"; do case "$w" in --output*|--upload-pack*|--exec*) OK=0 ;; esac; done ;;
        *) OK=0 ;;
      esac ;;
    gh)
      if [ "$1" = pr ]; then
        case "$2" in create|view|list|status|checks|diff) ;; *) OK=0 ;; esac
      else OK=0; fi ;;
    *) OK=0 ;;
  esac
}

DEPTH=0
# analyze CMD: run simple() on each simple command of CMD (pushes are checked inside bash -c too).
analyze() {
  [ $DEPTH -lt 4 ] || { OK=0; return; }
  DEPTH=$((DEPTH + 1))
  local saved="$ACWD" t
  local -a toks words
  gw_tokenize "$1"
  toks=("${TOKS[@]}"); words=()
  for t in "${toks[@]}" "$SEP"; do
    if [ "$t" = "$SEP" ]; then
      [ ${#words[@]} -gt 0 ] && simple "${words[@]}"
      words=()
    else
      words+=("$t")
    fi
  done
  ACWD="$saved"
  DEPTH=$((DEPTH - 1))
}

HD_BODY=""
analyze "$CMD"
[ -n "$HD_BODY" ] && OK=0

[ $OK = 1 ] && allow "routine git, pull request or read-only command${PUSHED:+ (push to$PUSHED)}"
exit 0
