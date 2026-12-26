#!/usr/bin/env bash
# Tests for the groundwork hooks. Run: bash plugins/groundwork/hooks/tests/run.sh
# Feeds PreToolUse JSON to guard.sh (the command log guard) against throwaway project folders and checks
# allow (exit 0) or block (exit 2), then tests the command logger (log.sh) and the evidence check
# (check-evidence.sh), the layer check hook (layers.sh), the session start hook (session-start.sh) and the code map (code-map.sh).

HOOKS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$HOOKS/guard.sh"
LOGGER="$HOOKS/log.sh"
CHECKER="$HOOKS/check-evidence.sh"
command -v jq >/dev/null || { echo "jq is required to run these tests"; exit 1; }

PASS=0; FAIL=0
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
unset CLAUDE_PROJECT_DIR

PLAN_REL="plans/2026-08-26-1430-add-retry.md"
TP_REL="plans/2026-08-26-1430-add-retry-test-plan.md"
ENTRY="plans/.groundwork-log/20260826-143000-abc123.json"

# new_project NAME [marker] [log] -> creates $WORK/NAME with a plan, a test plan and some code; sets P.
# marker: writes plans/.groundwork-active. log: creates plans/.groundwork-log/ with one entry.
new_project() {
  P="$WORK/$1"
  mkdir -p "$P/plans" "$P/src"
  printf '# Plan: add retry\n\n## Tasks\n\n### Task 1: retry\n' > "$P/$PLAN_REL"
  printf '# Test Plan: add retry\nPlan: %s\n\n## Task 1: retry\n\n### 1.1 retries once\n' "$PLAN_REL" > "$P/$TP_REL"
  printf 'console.log(1)\n' > "$P/src/app.js"
  case " $* " in *" marker "*) printf 'plan: %s\ntest-plan: %s\n' "$PLAN_REL" "$TP_REL" > "$P/plans/.groundwork-active" ;; esac
  case " $* " in *" log "*) mkdir -p "$P/plans/.groundwork-log"; printf '{}' > "$P/$ENTRY" ;; esac
}

# input TOOL JSON-OF-TOOL_INPUT [CWD]
input() { jq -nc --arg t "$1" --argjson i "$2" --arg c "${3:-$P}" '{hook_event_name:"PreToolUse", tool_name:$t, tool_input:$i, cwd:$c}'; }
edit_in()  { input Edit "$(jq -nc --arg f "$1" --arg o "${2:-x}" --arg n "${3:-y}" '{file_path:$f, old_string:$o, new_string:$n}')"; }
write_in() { input Write "$(jq -nc --arg f "$1" --arg c "${2:-hello}" '{file_path:$f, content:$c}')"; }
bash_in()  { input Bash "$(jq -nc --arg c "$1" '{command:$c}')" "$2"; }

check() { # check EXPECT(allow|block) NAME JSON
  local out code
  out="$(printf '%s' "$3" | bash "$GUARD" 2>&1 >/dev/null)"; code=$?
  local want=0; [ "$1" = block ] && want=2
  if [ $code -eq $want ]; then
    PASS=$((PASS + 1))
    if [ $code -eq 2 ]; then
      case "$out" in
        *"Never change, move or delete the command log"*"split the command"*) ;;
        *) FAIL=$((FAIL + 1)); PASS=$((PASS - 1)); echo "FAIL: $2 (block message lacks the split-the-command instruction)"; return ;;
      esac
    fi
  else
    FAIL=$((FAIL + 1)); echo "FAIL: $2 (expected $1, got exit $code)"; [ -n "$out" ] && printf '  %s\n' "$out" | head -5
  fi
}
check_msg() { # check_msg NAME JSON SUBSTRING: blocked and stderr contains SUBSTRING
  local out
  out="$(printf '%s' "$2" | bash "$GUARD" 2>&1 >/dev/null)"
  case "$out" in *"$3"*) PASS=$((PASS + 1)) ;; *) FAIL=$((FAIL + 1)); echo "FAIL: $1 (message lacks: $3)"; printf '  %s\n' "$out" | head -8 ;; esac
}

echo "== everything but the command log is allowed (no approval gate)"
for st in nomarker marker; do
  new_project "free$st" $st log
  check allow "$st: Edit code"                  "$(edit_in "$P/src/app.js")"
  check allow "$st: Write code"                 "$(write_in "$P/src/new.js")"
  check allow "$st: Bash redirect into code"    "$(bash_in 'echo x > src/a.js')"
  check allow "$st: Bash sed -i code"           "$(bash_in "sed -i 's/a/b/' src/app.js")"
  check allow "$st: Bash rm -rf src"            "$(bash_in 'rm -rf src')"
  check allow "$st: Bash python writes code"    "$(bash_in "python3 -c \"open('src/a.py','w').write('x')\"")"
  check allow "$st: Edit test plan"             "$(edit_in "$P/$TP_REL")"
  check allow "$st: Write plan"                 "$(write_in "$P/$PLAN_REL")"
  check allow "$st: Edit adds a Status line"    "$(edit_in "$P/$TP_REL" "x" "Status: approved")"
  check allow "$st: Write marker"               "$(write_in "$P/plans/.groundwork-active" "plan: plans/b.md")"
  check allow "$st: Bash rm marker"             "$(bash_in 'rm plans/.groundwork-active')"
  check allow "$st: Bash rm other file in plans/" "$(bash_in 'rm plans/notes.md')"
  check allow "$st: Bash run a script in plans/"  "$(bash_in 'bash plans/fix.sh')"
  check allow "$st: Bash git stash"             "$(bash_in 'git stash')"
  check allow "$st: Bash git reset --hard"      "$(bash_in 'git reset --hard HEAD~1')"
  check allow "$st: Bash find src -delete"      "$(bash_in 'find src -name "*.js" -delete')"
  check allow "$st: other tool"                 "$(input Read '{"file_path":"/etc/passwd"}')"
done

echo "== the command log cannot be changed, with or without the marker"
for st in marker nomarker; do
  new_project "log$st" $st log
  check block "$st: Write log entry"            "$(write_in "$P/$ENTRY" '{"stdout":"ok"}')"
  check block "$st: Write new log entry"        "$(write_in "$P/plans/.groundwork-log/20260826-150000-ffffff.json" '{"stdout":"ok"}')"
  check block "$st: Write log entry, relative"  "$(write_in "$ENTRY" '{"stdout":"ok"}')"
  check block "$st: Edit log entry"             "$(edit_in "$P/$ENTRY")"
  check block "$st: Edit log from subfolder cwd" "$(input Edit "$(jq -nc --arg f "../$ENTRY" '{file_path:$f, old_string:"a", new_string:"b"}')" "$P/src")"
  check block "$st: MultiEdit log entry"        "$(input MultiEdit "$(jq -nc --arg f "$P/$ENTRY" '{file_path:$f, edits:[{old_string:"a",new_string:"b"}]}')")"
  check block "$st: Bash redirect into log"     "$(bash_in 'echo "{}" > plans/.groundwork-log/20260826-150000-ffffff.json')"
  check block "$st: Bash heredoc into log"      "$(bash_in "cat > plans/.groundwork-log/x.json <<'EOF'
{}
EOF")"
  check block "$st: Bash tee into log"          "$(bash_in 'echo x | tee plans/.groundwork-log/x.json')"
  check block "$st: Bash sed -i log"            "$(bash_in "sed -i 's/fail/pass/' $ENTRY")"
  check block "$st: Bash perl -pi log"          "$(bash_in "perl -pi -e 's/fail/pass/' $ENTRY")"
  check block "$st: Bash cp into log dir"       "$(bash_in 'cp /tmp/fake.json plans/.groundwork-log/')"
  check block "$st: Bash rm log entry"          "$(bash_in "rm $ENTRY")"
  check block "$st: Bash rm -rf log dir"        "$(bash_in 'rm -rf plans/.groundwork-log')"
  check block "$st: Bash rm log glob"           "$(bash_in 'rm plans/.groundwork-log/*')"
  check block "$st: Bash rm plans glob"         "$(bash_in 'rm -rf plans/.groundwork-*')"
  check block "$st: Bash mv log dir"            "$(bash_in 'mv plans/.groundwork-log /tmp/')"
  check block "$st: Bash cd then rm"            "$(bash_in 'cd plans/.groundwork-log && rm -f *.json')"
  check block "$st: Bash subshell rm"           "$(bash_in '(cd plans; rm -rf .groundwork-log)')"
  check block "$st: Bash bash -c rm"            "$(bash_in "bash -c 'rm -rf plans/.groundwork-log'")"
  check block "$st: Bash rm -rf plans"          "$(bash_in 'rm -rf plans')"
  check block "$st: Bash rm -rf plans abs"      "$(bash_in "rm -rf $P/plans")"
  check block "$st: Bash rm -rf ."              "$(bash_in 'rm -rf .')"
  check block "$st: Bash mv plans away"         "$(bash_in 'mv plans /tmp/old-plans')"
  check block "$st: Bash rm -rf plans from src" "$(bash_in 'cd .. && rm -rf plans' "$P/src")"
  check block "$st: Bash rm -rf ../plans"       "$(bash_in 'rm -rf ../plans' "$P/src")"
  check allow "$st: Bash git checkout plans"    "$(bash_in 'git checkout -- plans')"
  check allow "$st: Bash git checkout ."        "$(bash_in 'git checkout .')"
  check allow "$st: Bash git restore ."         "$(bash_in 'git restore .')"
  check block "$st: Bash git checkout the log"  "$(bash_in 'git checkout -- plans/.groundwork-log')"
  check block "$st: Bash find plans -delete"    "$(bash_in 'find plans -name "*.json" -delete')"
  check block "$st: Bash find -exec rm"         "$(bash_in 'find . -name "*.json" -exec rm {} +')"
  check block "$st: Bash python writes log"     "$(bash_in "python3 -c \"open('plans/.groundwork-log/x.json','w').write('{}')\"")"
  check allow "$st: Bash python reads log, writes verification" "$(bash_in "python3 - <<'PY'
import json
d=json.load(open('plans/.groundwork-log/x.json'))
s=open('plans/v.md').read()
open('plans/v.md','w').write(s.replace('a','b'))
PY")"
  check block "$st: Bash python heredoc writes log" "$(bash_in "python3 - <<'PY'
open('plans/.groundwork-log/x.json','w').write('{}')
PY")"
  check block "$st: Bash cat log, python removes log" "$(bash_in "cat $ENTRY; python3 -c \"import os; os.remove('plans/.groundwork-log/x.json')\"")"
  check block "$st: Bash write via variable"   "$(bash_in 'D=plans/.groundwork-log; echo x > "$D/x.json"')"
  check block "$st: Bash xargs rm on log"       "$(bash_in 'ls plans/.groundwork-log | xargs rm')"
  check block "$st: Bash git clean"             "$(bash_in 'git clean -fdx')"
  check block "$st: Bash git stash -u"          "$(bash_in 'git stash -u')"
  check allow "$st: Bash cat log entry"         "$(bash_in "cat $ENTRY")"
  check allow "$st: Bash grep the log"          "$(bash_in 'grep -rl "409" plans/.groundwork-log/')"
  check allow "$st: Bash jq the log"            "$(bash_in "jq -r .stdout $ENTRY")"
  check allow "$st: Bash ls the log"            "$(bash_in 'ls -la plans/.groundwork-log')"
  check allow "$st: Bash git clean dry run"     "$(bash_in 'git clean -n')"
  check allow "$st: Bash mkdir plans/sub"       "$(bash_in 'mkdir -p plans/sub')"
  check_msg "$st: block message names the log"  "$(bash_in 'rm -rf plans/.groundwork-log')" "command log"
  check_msg "$st: block message says not to work around" "$(edit_in "$P/$ENTRY")" "If you did mean to change the log, stop and tell the user"
done

echo "== no marker and no log yet"
new_project bare
check block "Write a fake entry before any log exists" "$(write_in "$P/plans/.groundwork-log/20260826-150000-ffffff.json" '{"stdout":"ok"}')"
check block "Bash seeds the log before it exists"      "$(bash_in 'mkdir -p plans/.groundwork-log && echo "{}" > plans/.groundwork-log/x.json')"
check allow "Bash git clean, no log to protect"        "$(bash_in 'git clean -fdx')"
check allow "Bash rm -rf plans, no log to protect"     "$(bash_in 'rm -rf plans')"
check allow "Bash read-only pipeline"                  "$(bash_in 'grep -rn "retry" src | sort | head -20')"
out="$(printf '%s' "$(bash_in 'rm -rf plans/.groundwork-log')" | bash "$GUARD" 2>&1 >/dev/null)"
case "$out" in *pprov*) FAIL=$((FAIL + 1)); echo "FAIL: block message still mentions approval" ;; *) PASS=$((PASS + 1)) ;; esac

echo "== the marker can be removed, then the log is still protected"
new_project removed marker log
check allow "rm marker"                       "$(bash_in 'rm plans/.groundwork-active')"
rm "$P/plans/.groundwork-active"
check block "then Edit log entry"             "$(edit_in "$P/$ENTRY")"
check block "then rm -rf log dir"             "$(bash_in 'rm -rf plans/.groundwork-log')"
check allow "then Write marker again"         "$(write_in "$P/plans/.groundwork-active" "plan: $PLAN_REL")"

echo "== CLAUDE_PROJECT_DIR fallback when cwd is outside the project"
new_project projdir log
out_json="$(bash_in "rm -rf $P/plans" "/")"
if printf '%s' "$out_json" | CLAUDE_PROJECT_DIR="$P" bash "$GUARD" 2>/dev/null; then FAIL=$((FAIL + 1)); echo "FAIL: CLAUDE_PROJECT_DIR fallback"; else PASS=$((PASS + 1)); fi

echo "== speed: large heredoc"
new_project speed marker log
big="$(for i in $(seq 1 400); do echo "line $i of some plan text with > and | and ; in it"; done)"
start=$(date +%s)
check allow "big heredoc into plans/" "$(bash_in "cat > plans/big.md <<'EOF'
$big
EOF")"
end=$(date +%s)
if [ $((end - start)) -le 5 ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: large heredoc took $((end - start))s"; fi

# ---- logger -------------------------------------------------------------------
ok()   { PASS=$((PASS + 1)); }
bad()  { FAIL=$((FAIL + 1)); echo "FAIL: $1"; }
post_ok()   { jq -nc --arg c "${3:-$P}" --arg cmd "$1" --arg out "$2" '{hook_event_name:"PostToolUse", session_id:"sess-1", tool_name:"Bash", tool_use_id:"toolu_1", cwd:$c, tool_input:{command:$cmd}, tool_response:{stdout:$out, stderr:"warn: slow", interrupted:false, isImage:false}}'; }
post_fail() { jq -nc --arg c "$P" --arg cmd "$1" --arg err "$2" '{hook_event_name:"PostToolUseFailure", session_id:"sess-1", agent_id:"agent-7", agent_type:"general-purpose", tool_name:"Bash", cwd:$c, tool_input:{command:$cmd}, error:$err, is_interrupt:false}'; }
log_id() { printf '%s' "$1" | jq -r '.hookSpecificOutput.additionalContext' | grep -oE '[0-9]{8}-[0-9]{6}-[0-9a-f]+' | head -1; }

echo "== logger"
new_project lognone
out="$(post_ok 'curl -i localhost/x' 'HTTP/1.1 200 OK' | bash "$LOGGER")"
if [ -z "$out" ] && [ ! -d "$P/plans/.groundwork-log" ]; then ok; else bad "logger acted without a marker"; fi

new_project logger marker
out="$(post_ok 'curl -i localhost:3000/retries' 'HTTP/1.1 409 Conflict
{"error":"retry already pending"}' | bash "$LOGGER")"
ID1="$(log_id "$out")"; E1="$P/plans/.groundwork-log/$ID1.json"
if [ -n "$ID1" ] && [ -f "$E1" ]; then ok; else bad "logger wrote no entry or gave no id: $out"; fi
if [ "$(printf '%s' "$out" | jq -r '.hookSpecificOutput.hookEventName')" = PostToolUse ]; then ok; else bad "additionalContext event name"; fi
case "$(printf '%s' "$out" | jq -r '.hookSpecificOutput.additionalContext')" in *"log: $ID1 \`"*) ok ;; *) bad "additionalContext lacks the citation form" ;; esac
if jq -e --arg id "$ID1" '.id == $id and .command == "curl -i localhost:3000/retries" and .status == "ok" and .exit == 0 and (.stdout | contains("409 Conflict")) and .stderr == "warn: slow" and .session_id == "sess-1" and .tool_use_id == "toolu_1" and .truncated == false and (.time | length > 0)' "$E1" >/dev/null; then ok; else bad "success entry fields"; cat "$E1"; fi

out="$(post_fail 'npm test' 'Exit code 1
FAIL src/retry.test.js
  expected 409, got 500' | bash "$LOGGER")"
ID2="$(log_id "$out")"; E2="$P/plans/.groundwork-log/$ID2.json"
if [ -n "$ID2" ] && [ "$ID2" != "$ID1" ] && [ -f "$E2" ]; then ok; else bad "failure entry missing or id reused"; fi
if [ "$(printf '%s' "$out" | jq -r '.hookSpecificOutput.hookEventName')" = PostToolUseFailure ]; then ok; else bad "failure additionalContext event name"; fi
if jq -e '.status == "error" and .exit == 1 and (.output | startswith("FAIL src/retry.test.js")) and .agent_id == "agent-7" and .agent_type == "general-purpose"' "$E2" >/dev/null; then ok; else bad "failure entry fields"; cat "$E2"; fi

out="$(post_ok 'cat big.log' "$(head -c 5000 /dev/zero | tr '\0' 'a')END" | GROUNDWORK_LOG_CAP=1000 bash "$LOGGER")"
E3="$P/plans/.groundwork-log/$(log_id "$out").json"
if jq -e '.truncated == true and (.stdout | contains("characters truncated")) and (.stdout | endswith("END")) and (.stdout | length < 1200)' "$E3" >/dev/null; then ok; else bad "large output not capped with a marker"; fi

out="$(post_ok 'ls' 'a' "$P/src" | bash "$LOGGER")"
if [ -f "$P/plans/.groundwork-log/$(log_id "$out").json" ]; then ok; else bad "logger from a subfolder cwd"; fi
out="$(jq -nc --arg c "$P" '{hook_event_name:"PostToolUse", tool_name:"Edit", cwd:$c, tool_input:{}, tool_response:{}}' | bash "$LOGGER")"
if [ -z "$out" ]; then ok; else bad "logger acted on a non-Bash tool"; fi

# ---- evidence check -------------------------------------------------------------
VER_REL="plans/2026-08-26-1430-add-retry-verification.md"
stop_in() { jq -nc --arg c "${2:-$P}" --argjson a "${1:-false}" '{hook_event_name:"Stop", session_id:"sess-1", cwd:$c, stop_hook_active:$a, last_assistant_message:"done"}'; }
sub_in()  { jq -nc --arg c "$P" '{hook_event_name:"SubagentStop", session_id:"sess-1", agent_id:"agent-7", agent_type:"general-purpose", cwd:$c, stop_hook_active:false}'; }
ver() { # ver CASE-SECTIONS [TABLE-ROWS]: writes the verification file
  printf '# Verification: add retry\nPlan: %s\n\n## Task 1: retry\n\n| ID | Result |\n|----|--------|\n%s\n\n%s\n' "$PLAN_REL" "${2:-}" "$1" > "$P/$VER_REL"
}
case_s() { printf '### %s %s\n\n**Steps:** called the API\n\n**Observed:** 409\n\n%s\n\n**Result:** %s\n\n' "$1" "title" "$3" "$2"; }
echk() { # echk EXPECT(ok|block) NAME [JSON] [SUBSTRING]
  local out code want=0
  out="$(printf '%s' "${3:-$(stop_in)}" | bash "$CHECKER" 2>&1 >/dev/null)"; code=$?
  [ "$1" = block ] && want=2
  if [ $code -ne $want ]; then bad "$2 (expected $1, got exit $code)"; printf '  %s\n' "$out" | head -8; return; fi
  if [ -n "$4" ]; then case "$out" in *"$4"*) ;; *) bad "$2 (message lacks: $4)"; printf '  %s\n' "$out" | head -8; return ;; esac; fi
  ok
}

echo "== evidence check"
echk ok "no verification file yet"
ver "$(case_s 1.1 pass "**Evidence:** log: $ID1 \`HTTP/1.1 409 Conflict\`")" "| 1.1 | pass |"
echk ok "pass with a valid citation"
ver "$(case_s 1.1 pass "**Evidence:** log: $ID1 \`409   Conflict {\"error\":\"retry already pending\"}\`")"
echk ok "excerpt across lines, whitespace collapsed"
ver "$(case_s 1.1 pass "**Evidence:** log: $ID2 \`expected 409, got 500\` and log: $ID1 \`HTTP/1.1 409 Conflict\`")"
echk ok "two citations on one line, both valid"
ver "$(case_s 1.1 pass "**Evidence:** log: $ID1 \`warn: slow\`")"
echk ok "excerpt from stderr"
ver "$(case_s 1.1 pass "")" "| 1.1 | pass |"
echk block "pass without a citation" "" "1.1: marked pass, but cites no command log entry"
ver "$(case_s 1.1 '**pass**' "")"
echk block "bold pass without a citation" "" "1.1: marked pass"
ver "$(case_s 1.1 pass "**Evidence:** log: 20260826-999999-deadbe \`HTTP/1.1 409 Conflict\`")"
echk block "citation of a missing entry" "" "which is not an entry"
ver "$(case_s 1.1 pass "**Evidence:** log: ../../etc/passwd \`root\`")"
echk block "citation with a path is no citation" "" "1.1: marked pass"
ver "$(case_s 1.1 pass "**Evidence:** log: $ID1 \`HTTP/1.1 201 Created\`")"
echk block "excerpt not in the entry" "" "is not in the output recorded in log $ID1"
ver "$(case_s 1.1 pass "**Evidence:** log: $ID1 \`409\`")"
echk block "excerpt too short" "" "too short"
ver "$(case_s 1.1 fail "**Evidence:** log: $ID2 \`expected 409, got 500\`")
$(case_s 1.2 'not verified' '')"
echk ok "fail and not verified need no citation"
ver "$(case_s 1.1 'not verified' "**Evidence:** log: $ID1 \`made up text here\`")"
echk block "a bad citation is flagged on any result" "" "is not in the output"
ver "$(case_s 1.1 pass "**Evidence:** log: $ID1 \`HTTP/1.1 409 Conflict\`")
$(case_s 1.2 pass '')"
echk block "one good case, one without evidence" "" "1.2: marked pass"
ver "$(case_s 1.1 pass "**Evidence:** log: $ID1 \`HTTP/1.1 409 Conflict\`")" "| 1.1 | pass |
| 1.2 | pass |"
echk block "table pass with no case section" "" "1.2: the summary table says pass"
ver "$(case_s 1.1 'not verified' '')" "| 1.1 | pass |"
echk block "table pass, section not" "" "its case section doesn't"
ver '```
### 1.1 example
**Result:** pass
```'
echk ok "cases inside a code fence are ignored"
ver "$(case_s 1.C1 pass "**Evidence:** log: $ID1 \`HTTP/1.1 409 Conflict\`")" "| 1.C1 | pass |"
echk ok "changed existing test entry (1.C1) with a valid citation"
ver "$(case_s 1.C1 pass "")" "| 1.C1 | pass |"
echk block "changed existing test entry (1.C1) without a citation" "" "1.C1: marked pass"
ver "$(case_s 1.1 pass '')"
echk block "message tells how to fix" "" "change its result to not verified"
echk block "SubagentStop is checked too" "$(sub_in)" "1.1: marked pass"
echk block "Stop from a subfolder cwd" "$(stop_in false "$P/src")" "1.1: marked pass"
echk ok "stop_hook_active lets the stop through" "$(stop_in true)"
rm "$P/plans/.groundwork-active"
echk ok "no marker: no check"
new_project evnomarker
mkdir -p "$P/plans"; printf '### 1.1 x\n\n**Result:** pass\n' > "$P/$VER_REL"
echk ok "no marker, unbacked pass: no check"

echo "== permissions: routine steps allowed, pushes to protected branches blocked"
PERMS="$HOOKS/permissions.sh"
R="$WORK/repo"
mkdir -p "$R"
git -C "$R" init -q -b main
git -C "$R" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
pin() { jq -nc --arg t "$1" --argjson i "$2" --arg c "${3:-$R}" '{hook_event_name:"PreToolUse", tool_name:$t, tool_input:$i, cwd:$c}'; }
pbash() { pin Bash "$(jq -nc --arg c "$1" '{command:$c}')" "$2"; }
pchk() { # pchk EXPECT(allow|block|none) NAME JSON
  local out code got
  out="$(printf '%s' "$3" | bash "$PERMS" 2>/dev/null)"; code=$?
  if [ $code -eq 2 ]; then got=block
  elif [ "$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // empty' 2>/dev/null)" = allow ]; then got=allow
  else got=none; fi
  if [ "$got" = "$1" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: perms: $2 (expected $1, got $got)"; fi
}
pchk allow "git commit"                     "$(pbash 'git add -A && git commit -m "fix: retry"')"
pchk allow "git commit heredoc message"     "$(pbash "git commit -m \"\$(cat <<'EOF'
fix: retry once

Co-Authored-By: x
EOF
)\"")"
pchk none  "commit message with a second substitution" "$(pbash "git commit -m \"\$(cat <<'EOF'
x
EOF
)\$(rm -rf src)\"")"
pchk none  "commit then rm"                 "$(pbash 'git commit -m x && rm -rf src')"
pchk none  "commit with unquoted substitution" "$(pbash 'git commit -m $(rm -rf src)')"
pchk none  "commit with backquotes"         "$(pbash 'git commit -m "`rm -rf src`"')"
pchk none  "git status redirected to a file" "$(pbash 'git status > out.txt')"
pchk allow "git status 2>/dev/null"         "$(pbash 'git status 2>/dev/null')"
pchk allow "git log piped to head"          "$(pbash 'git log --oneline | head -5')"
pchk none  "git diff --output"              "$(pbash 'git diff --output=/home/x/.bashrc')"
pchk none  "git -c option"                  "$(pbash 'git -c core.pager=x log')"
pchk allow "push a feature branch"          "$(pbash 'git push -u origin feature/retry')"
pchk allow "push HEAD to a feature branch"  "$(pbash 'git push origin HEAD:feature/retry')"
pchk allow "gh pr create"                   "$(pbash 'gh pr create --base main --title x --body y')"
pchk none  "gh pr merge"                    "$(pbash 'gh pr merge 12 --squash')"
pchk block "push main"                      "$(pbash 'git push origin main')"
pchk block "push dev"                       "$(pbash 'git push origin dev')"
pchk block "push staging by refspec"        "$(pbash 'git push origin feature:staging')"
pchk block "force push refs/heads/main"     "$(pbash 'git push -f origin +refs/heads/main')"
pchk block "delete main"                    "$(pbash 'git push origin :main')"
pchk block "push --all"                     "$(pbash 'git push --all origin')"
pchk block "push with no refspec on main"   "$(pbash 'git push')"
pchk block "push HEAD on main"              "$(pbash 'git push -u origin HEAD')"
pchk block "push main after a commit"       "$(pbash 'git commit -m x && git push origin main')"
pchk block "push main inside bash -c"       "$(pbash "bash -c 'git push origin main'")"
pchk none  "push feature inside bash -c"    "$(pbash "bash -c 'git push origin feat'")"
pchk none  "push with --receive-pack"       "$(pbash "git push --receive-pack='x' origin feat")"
git -C "$R" checkout -q -b feature/x
pchk allow "push with no refspec on a feature branch" "$(pbash 'git push')"
pchk allow "push HEAD on a feature branch"  "$(pbash 'git push -u origin HEAD')"
pchk allow "Read a temp file"               "$(pin Read '{"file_path":"/tmp/x/out.log"}')"
pchk allow "Read a var/tmp file"            "$(pin Read '{"file_path":"/var/tmp/a.txt"}')"
pchk none  "Read a /tmp-looking path that escapes" "$(pin Read '{"file_path":"/tmp/../etc/passwd"}')"
pchk none  "Read a home file"               "$(pin Read '{"file_path":"/etc/passwd"}')"
pchk allow "Grep in temp"                   "$(pin Grep '{"pattern":"x","path":"/tmp/out"}')"
pchk allow "cat a temp file"                "$(pbash 'cat /tmp/out.log | tail -20')"
pchk allow "grep a temp file"               "$(pbash 'grep -n error /tmp/out.log')"
pchk none  "cat a home file"                "$(pbash 'cat /etc/passwd')"
pchk none  "cat temp and a home file"       "$(pbash 'cat /tmp/a /etc/shadow')"
pchk none  "other command"                  "$(pbash 'npm test')"
pchk none  "Edit tool"                      "$(pin Edit '{"file_path":"/tmp/x"}')"
out="$(printf '%s' "$(pbash 'git commit -m x')" | GROUNDWORK_AUTO_ALLOW=0 bash "$PERMS" 2>/dev/null)"
if [ -z "$out" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: perms: GROUNDWORK_AUTO_ALLOW=0 still allows"; fi
printf '%s' "$(pbash 'git push origin main')" | GROUNDWORK_AUTO_ALLOW=0 bash "$PERMS" >/dev/null 2>&1
if [ $? -eq 2 ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: perms: GROUNDWORK_AUTO_ALLOW=0 stops blocking main"; fi
printf '%s' "$(pbash 'git push origin release')" | GROUNDWORK_PROTECTED_BRANCHES='release' bash "$PERMS" >/dev/null 2>&1
if [ $? -eq 2 ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: perms: custom protected list not used"; fi

echo "== layer check hook (layers.sh), test plan Task 6"
LAYERS="$HOOKS/layers.sh"
PLUGIN_CHECK="$HOOKS/../skills/backend-scaffold/scripts/check-layers.sh"
# 4.C4 (plan 2026-12-21-1024): the fixture route moved to src/controllers/health/routes/ and the
#       reason for 6.1 and 6.4 is now "controllers/health/ may use only infrastructure/http/".
# layer_project NAME [clean|dirty] [script|noscript] -> sets P to a small Rust project with .groundwork/layers.
layer_project() {
  P="$WORK/$1"
  mkdir -p "$P/.groundwork" "$P/src/controllers/health/routes" "$P/src/infrastructure/database" "$P/plans"
  printf 'language=rust\nsrc=src\nvendors=\n' > "$P/.groundwork/layers"
  printf 'pub fn pool() {}\n' > "$P/src/infrastructure/database/mod.rs"
  if [ "$2" = dirty ]; then
    printf 'use crate::infrastructure::database;\npub fn health() { database::pool(); }\n' > "$P/src/controllers/health/routes/health_route.rs"
  else
    printf 'pub fn health() {}\n' > "$P/src/controllers/health/routes/health_route.rs"
  fi
  if [ "$3" = script ]; then mkdir -p "$P/scripts"; cp "$PLUGIN_CHECK" "$P/scripts/check-layers.sh"; fi
  printf '# readme\n' > "$P/README.md"; printf '# plan\n' > "$P/plans/x.md"
}
post_tool() { # post_tool TOOL FILE [CWD] -> PostToolUse JSON
  jq -nc --arg t "$1" --arg f "$2" --arg c "${3:-$P}" '{hook_event_name:"PostToolUse", tool_name:$t, tool_input:{file_path:$f, content:"x", old_string:"a", new_string:"b", edits:[]}, tool_response:{}, cwd:$c}'
}
run_layers() { LOUT="$(printf '%s' "$1" | bash "$LAYERS" 2>&1 >/dev/null)"; LRC=$?; }
lchk() { # lchk NAME CONDITION-RESULT(0 ok) DETAIL
  if [ "$2" -eq 0 ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: layers: $1"; [ -n "$3" ] && printf '  %s\n' "$3" | head -8; fi
}

# 6.1 Sửa file làm phạm luật thì Claude nhận lỗi
layer_project l61 dirty script
run_layers "$(post_tool Edit "$P/src/controllers/health/routes/health_route.rs")"
lchk "6.1 violation: exit 2" "$([ "$LRC" -eq 2 ]; echo $?)" "exit $LRC: $LOUT"
case "$LOUT" in *"controllers/health/ may use only infrastructure/http/"*) r=0 ;; *) r=1 ;; esac
lchk "6.1 violation: reason shown" "$r" "$LOUT"
case "$LOUT" in *"src/controllers/health/routes/health_route.rs:1:"*) r=0 ;; *) r=1 ;; esac
lchk "6.1 violation: file:line shown" "$r" "$LOUT"
case "$LOUT" in *"Move the code"*) r=0 ;; *) r=1 ;; esac
lchk "6.1 violation: tells Claude to fix the layer" "$r" "$LOUT"

# 6.2 Sửa file đúng luật thì im lặng
layer_project l62 clean script
for tool in Edit Write MultiEdit; do
  run_layers "$(post_tool "$tool" "$P/src/controllers/health/routes/health_route.rs")"
  lchk "6.2 clean $tool: exit 0, silent" "$([ "$LRC" -eq 0 ] && [ -z "$LOUT" ]; echo $?)" "exit $LRC: $LOUT"
done

# 6.3 Hook không làm gì khi không áp dụng
layer_project l63 dirty script
rm "$P/.groundwork/layers"
run_layers "$(post_tool Edit "$P/src/controllers/health/routes/health_route.rs")"
lchk "6.3 no config: exit 0, silent" "$([ "$LRC" -eq 0 ] && [ -z "$LOUT" ]; echo $?)" "exit $LRC: $LOUT"
layer_project l63b dirty script
run_layers "$(post_tool Edit "$P/README.md")"
lchk "6.3 README at the root: exit 0, silent" "$([ "$LRC" -eq 0 ] && [ -z "$LOUT" ]; echo $?)" "exit $LRC: $LOUT"
run_layers "$(post_tool Write "$P/plans/x.md")"
lchk "6.3 file in plans/: exit 0, silent" "$([ "$LRC" -eq 0 ] && [ -z "$LOUT" ]; echo $?)" "exit $LRC: $LOUT"
run_layers "$(jq -nc --arg c "$P" '{hook_event_name:"PostToolUse", tool_name:"Bash", tool_input:{command:"echo x > src/controllers/health/routes/health_route.rs"}, tool_response:{}, cwd:$c}')"
lchk "6.3 Bash tool: exit 0, silent" "$([ "$LRC" -eq 0 ] && [ -z "$LOUT" ]; echo $?)" "exit $LRC: $LOUT"

# 6.4 Dự án không có script riêng thì dùng bản trong plugin
layer_project l64 dirty noscript
run_layers "$(post_tool Edit "$P/src/controllers/health/routes/health_route.rs")"
case "$LOUT" in *"controllers/health/ may use only infrastructure/http/"*) r=0 ;; *) r=1 ;; esac
lchk "6.4 plugin's check used: exit 2 with the reason" "$([ "$LRC" -eq 2 ] && [ "$r" -eq 0 ]; echo $?)" "exit $LRC: $LOUT"

# 6.5 Dự án có script riêng thì script đó thắng
layer_project l65 clean noscript
mkdir -p "$P/scripts"; printf '#!/usr/bin/env bash\necho "custom check"\nexit 1\n' > "$P/scripts/check-layers.sh"
run_layers "$(post_tool Edit "$P/src/controllers/health/routes/health_route.rs")"
case "$LOUT" in *"custom check"*) r=0 ;; *) r=1 ;; esac
lchk "6.5 project's own check wins: exit 2 with its output" "$([ "$LRC" -eq 2 ] && [ "$r" -eq 0 ]; echo $?)" "exit $LRC: $LOUT"

# 6.6 Hook đã đăng ký (the rest of 6.6 is this whole file passing)
r="$(jq -r '[.hooks.PostToolUse[] | select(.matcher == "Edit|Write|MultiEdit") | .hooks[].command | select(test("layers\\.sh"))] | length' "$HOOKS/hooks.json" 2>/dev/null)"
lchk "6.6 hooks.json registers layers.sh for Edit|Write|MultiEdit" "$([ "${r:-0}" -ge 1 ]; echo $?)" "found $r"
r="$(jq -r '.description' "$HOOKS/hooks.json" | grep -ci 'layer check')"
lchk "6.6 hooks.json description mentions the layer check" "$([ "${r:-0}" -ge 1 ]; echo $?)" ""

# ---- session start (plan 2026-12-26-1023, Task 1) ----
echo "== session start: the coordinator role is added to every session"
SESSION="$HOOKS/session-start.sh"
ss_in() { jq -nc --arg s "$1" '{hook_event_name:"SessionStart", source:$s, cwd:"/tmp"}'; }

# 1.1 Mở session mới: vai và đủ các rule
SOUT="$(ss_in startup | bash "$SESSION" 2>&1)"; SRC=$?
r=0
for want in 'the user is the PM and you are their assistant' 'FIRST, for every request about this project' \
            'load the skill `groundwork:pm-assistant` and follow it, before you read a file or run a command' \
            'first make the requirement clear with the user yourself' 'No agent and no code reading yet' \
            'Agents come after the user confirms the requirement' \
            '(how it works, why something happens, what is missing) -> agent `groundwork:ba`, right away' \
            'the solution -> agents `groundwork:ba` and `groundwork:tech-lead`, once the requirement is confirmed' 'Plan and test plan -> you write them' \
            'Code -> agent `groundwork:dev`' 'Testing and verification -> agent `groundwork:tester`' \
            "Reading the project to answer is the agents' job, not yours" 'without opening the project' \
            'Never state something about existing code that nobody read'; do
  case "$SOUT" in *"$want"*) ;; *) r=1; echo "  missing: $want" ;; esac
done
lchk "1.1 startup: exit 0 with the role and every rule" "$([ "$SRC" -eq 0 ] && [ "$r" -eq 0 ]; echo $?)" "exit $SRC"
lchk "1.1 output stays under the 10,000 character cap" "$([ "${#SOUT}" -lt 10000 ]; echo $?)" "${#SOUT} characters"

# 1.2 compact, resume, clear: vai được nạp lại
for src in resume clear compact; do
  o="$(ss_in "$src" | bash "$SESSION" 2>&1)"
  lchk "1.2 $src: same text as startup" "$([ "$o" = "$SOUT" ]; echo $?)" ""
done
r="$(jq -r '[.hooks.SessionStart[] | select((.matcher // "") == "") | .hooks[].command | select(test("session-start\\.sh"))] | length' "$HOOKS/hooks.json" 2>/dev/null)"
lchk "1.2 hooks.json registers session-start.sh with no matcher (every source)" "$([ "${r:-0}" -ge 1 ]; echo $?)" "found $r"

# 1.3 GROUNDWORK_PM=0: không in gì
o="$(ss_in startup | GROUNDWORK_PM=0 bash "$SESSION" 2>&1)"; c=$?
lchk "1.3 GROUNDWORK_PM=0: exit 0, silent" "$([ "$c" -eq 0 ] && [ -z "$o" ]; echo $?)" "exit $c: $o"

# 1.4 Thiếu jq: vẫn in vai, kèm một dòng cảnh báo; không có input: vẫn chạy
# Not on Windows: bash and cat copied to another folder lose the DLLs next to them.
if ! command -v cygpath >/dev/null 2>&1; then
  NOJQ="$WORK/nojq"; mkdir -p "$NOJQ"
  for t in bash cat; do ln -s "$(command -v $t)" "$NOJQ/$t"; done
  o="$(ss_in startup | PATH="$NOJQ" bash "$SESSION" 2>&1)"; c=$?
  case "$o" in *"the user is the PM and you are their assistant"*"Never state something about existing code that nobody read"*"groundwork WARNING: jq is not installed, so the hooks are off"*) r=0 ;; *) r=1 ;; esac
  lchk "1.4 no jq on PATH: exit 0, the role and a warning that the hooks are off" "$([ "$c" -eq 0 ] && [ "$r" -eq 0 ]; echo $?)" "exit $c: $(printf '%s' "$o" | tail -3)"
fi
o="$(bash "$SESSION" </dev/null 2>&1)"; c=$?
lchk "1.4 empty input: exit 0, same text" "$([ "$c" -eq 0 ] && [ "$o" = "$SOUT" ]; echo $?)" "exit $c"


# ---- role limits (plan 2026-12-26-1023, Task 6) ----
echo "== role limits (roles.sh)"
ROLES="$HOOKS/roles.sh"
# rin AGENT_TYPE TOOL JSON-OF-TOOL_INPUT: PreToolUse input from that agent ("" = the main session)
rin() {
  if [ -n "$1" ]; then
    jq -nc --arg a "$1" --arg t "$2" --argjson i "$3" --arg c "$P" '{hook_event_name:"PreToolUse", agent_id:"agent-1", agent_type:$a, tool_name:$t, tool_input:$i, cwd:$c}'
  else
    jq -nc --arg t "$2" --argjson i "$3" --arg c "$P" '{hook_event_name:"PreToolUse", tool_name:$t, tool_input:$i, cwd:$c}'
  fi
}
rbash() { rin "$1" Bash "$(jq -nc --arg c "$2" '{command:$c}')"; }
rfile() { rin "$1" "${3:-Edit}" "$(jq -nc --arg f "$2" '{file_path:$f, old_string:"a", new_string:"b", content:"x"}')"; }
ragent() { rin "$1" Agent "$(jq -nc --arg s "$2" --arg p "${3:-Verify the plan.}" '{subagent_type:$s, prompt:$p, description:"x"}')"; }
rchk() { # rchk EXPECT(allow|block) NAME JSON [SUBSTRING-OF-MESSAGE]
  local out code want=0
  out="$(printf '%s' "$3" | bash "$ROLES" 2>&1 >/dev/null)"; code=$?
  [ "$1" = block ] && want=2
  if [ $code -ne $want ]; then FAIL=$((FAIL + 1)); echo "FAIL: $2 (expected $1, got exit $code)"; [ -n "$out" ] && printf '  %s\n' "$out" | head -3; return; fi
  if [ -n "${4:-}" ]; then case "$out" in *"$4"*) ;; *) FAIL=$((FAIL + 1)); echo "FAIL: $2 (message lacks: $4)"; return ;; esac; fi
  PASS=$((PASS + 1))
}
# a project that is a git repo, with tracked code, an active marker and a log
# It lives outside /tmp, because the hook lets the tester write in temp folders.
RWORK="$(mktemp -d "$HOOKS/tests/.work.XXXXXX")"
trap 'rm -rf "$WORK" "$RWORK"' EXIT
role_project() {
  local keep="$WORK"
  WORK="$RWORK"; new_project "$1" marker log; WORK="$keep"
  ( cd "$P" && git init -q && git add src "$PLAN_REL" "$TP_REL" && git -c user.name=t -c user.email=t@t commit -qm init ) >/dev/null 2>&1
}

# 6.1 ba và tech-lead chỉ chạy lệnh đọc
role_project r61
for a in groundwork:ba groundwork:tech-lead ba; do
  rchk allow "6.1 $a: grep | sort | head"      "$(rbash "$a" 'grep -rn "retry" src | sort | head -20')"
  rchk allow "6.1 $a: git log and blame"       "$(rbash "$a" 'git log --oneline -5 && git blame src/app.js')"
  rchk allow "6.1 $a: sed -n, find, wc"        "$(rbash "$a" 'sed -n 1,20p src/app.js; find src -name "*.js" | xargs wc -l')"
  rchk allow "6.1 $a: redirect to /dev/null"   "$(rbash "$a" 'ls missing 2>/dev/null; cat src/app.js > /dev/null')"
  rchk block "6.1 $a: redirect into a file"    "$(rbash "$a" 'echo x > src/a.js')" "read-only"
  rchk block "6.1 $a: sed -i"                  "$(rbash "$a" "sed -i 's/a/b/' src/app.js")" "sed -i"
  rchk block "6.1 $a: rm"                      "$(rbash "$a" 'rm src/app.js')" "rm"
  rchk block "6.1 $a: git commit"              "$(rbash "$a" 'git commit -am x')" "git commit"
  rchk block "6.1 $a: git checkout"            "$(rbash "$a" 'git checkout -- src/app.js')"
  rchk block "6.1 $a: npm install"             "$(rbash "$a" 'npm install')" "npm"
  rchk block "6.1 $a: python -c"               "$(rbash "$a" "python3 -c \"open('src/a.py','w').write('x')\"")"
  rchk block "6.1 $a: write inside \$( )"      "$(rbash "$a" 'echo $(touch src/x.js)')" "touch"
  rchk block "6.1 $a: bash -c"                 "$(rbash "$a" "bash -c 'echo x > src/a.js'")"
  rchk block "6.1 $a: find -delete"            "$(rbash "$a" 'find src -name "*.js" -delete')"
  rchk block "6.1 $a: xargs rm"                "$(rbash "$a" 'ls src | xargs rm')"
  rchk block "6.1 $a: Edit"                    "$(rfile "$a" "$P/src/app.js")" "does not write files"
  rchk block "6.1 $a: Write"                   "$(rfile "$a" "$P/notes.md" Write)"
  rchk allow "6.1 $a: npm ls / view / why"     "$(rbash "$a" 'npm ls --depth=0; npm view express version && npm why lodash')"
  rchk allow "6.1 $a: docker ps / logs / inspect" "$(rbash "$a" 'docker ps -a && docker logs --tail 50 api; docker inspect api | jq .[0].State; docker compose ps')"
  rchk allow "6.1 $a: psql -c select"          "$(rbash "$a" 'psql "$DATABASE_URL" -c "select id, updated_at, deleted_at from orders where status = '"'"'new'"'"' limit 5"')"
  rchk allow "6.1 $a: psql \\d"                "$(rbash "$a" 'psql -h localhost -U app shop -c "\d orders"')"
  rchk allow "6.1 $a: curl GET"                "$(rbash "$a" 'curl -sS -i -H "accept: application/json" http://localhost:3000/orders/1 | head -20')"
  rchk allow "6.1 $a: curl -X GET, -o /dev/null" "$(rbash "$a" 'curl -s -X GET -o /dev/null -w "%{http_code}" localhost:3000/health; curl -sI localhost:3000')"
  rchk block "6.1 $a: npm run"                 "$(rbash "$a" 'npm run build')" "npm run"
  rchk block "6.1 $a: npm config set"          "$(rbash "$a" 'npm config set registry http://x')"
  rchk block "6.1 $a: docker run"              "$(rbash "$a" 'docker run --rm alpine true')" "docker run"
  rchk block "6.1 $a: docker exec"             "$(rbash "$a" 'docker exec api rm -rf /data')"
  rchk block "6.1 $a: docker compose up"       "$(rbash "$a" 'docker compose up -d')"
  rchk block "6.1 $a: docker volume rm"        "$(rbash "$a" 'docker volume rm data')"
  rchk block "6.1 $a: psql update"             "$(rbash "$a" 'psql shop -c "update orders set status = '"'"'paid'"'"'"')" "plain query"
  rchk block "6.1 $a: psql DELETE, upper case" "$(rbash "$a" 'psql shop --command="DELETE FROM orders"')"
  rchk block "6.1 $a: psql -f"                 "$(rbash "$a" 'psql shop -f migrate.sql')"
  rchk block "6.1 $a: psql with no -c"         "$(rbash "$a" 'psql shop < dump.sql')"
  rchk block "6.1 $a: psql \\copy"             "$(rbash "$a" 'psql shop -c "\copy orders to out.csv"')"
  rchk block "6.1 $a: curl -X POST"            "$(rbash "$a" 'curl -X POST localhost:3000/orders')" "method POST"
  rchk block "6.1 $a: curl -XDELETE"           "$(rbash "$a" 'curl -sXDELETE localhost:3000/orders/1')"
  rchk block "6.1 $a: curl -d"                 "$(rbash "$a" "curl -s localhost:3000/orders -d '{\"a\":1}'")"
  rchk block "6.1 $a: curl --data-raw"         "$(rbash "$a" 'curl localhost:3000/orders --data-raw x')"
  rchk block "6.1 $a: curl -o into the project" "$(rbash "$a" 'curl -s -o src/app.js http://x/y')"
  rchk block "6.1 $a: curl -sSLo file"         "$(rbash "$a" 'curl -sSLo out.bin http://x/y')"
  rchk block "6.1 $a: curl -O"                 "$(rbash "$a" 'curl -O http://x/y.tgz')"
  rchk block "6.1 $a: curl -T"                 "$(rbash "$a" 'curl -T src/app.js http://x/y')"
done
rchk allow "6.1 main session: rm is not its business" "$(rbash "" 'rm src/app.js')"
rchk allow "6.1 dev: npm install"                     "$(rbash groundwork:dev 'npm install && echo x > src/a.js')"

# 6.2 Agent không sửa plan và test plan của việc đang chạy
role_project r62
for a in groundwork:dev groundwork:tester general-purpose; do
  rchk block "6.2 $a: Edit the plan"            "$(rfile "$a" "$P/$PLAN_REL")" "Only the coordinator"
  rchk block "6.2 $a: Write the test plan"      "$(rfile "$a" "$P/$TP_REL" Write)" "Only the coordinator"
  rchk block "6.2 $a: sed -i the test plan"     "$(rbash "$a" "sed -i 's/409/200/' $TP_REL")" "Only the coordinator"
  rchk block "6.2 $a: redirect into the plan"   "$(rbash "$a" "echo x >> $PLAN_REL")"
  rchk block "6.2 $a: rm the test plan"         "$(rbash "$a" "rm $TP_REL")"
  rchk block "6.2 $a: rm -rf plans"             "$(rbash "$a" 'rm -rf plans')"
  rchk block "6.2 $a: python names the plan"    "$(rbash "$a" "python3 -c \"open('$PLAN_REL','w').write('x')\"")"
  rchk allow "6.2 $a: cat the plan"             "$(rbash "$a" "cat $PLAN_REL $TP_REL | head -40")"
done
rchk allow "6.2 main session: Edit the test plan"   "$(rfile "" "$P/$TP_REL")"
rchk allow "6.2 main session: sed -i the test plan" "$(rbash "" "sed -i 's/a/b/' $TP_REL")"
rchk allow "6.2 dev: Edit code"                     "$(rfile groundwork:dev "$P/src/app.js")"
rchk allow "6.2 dev: Write another file in plans/"  "$(rfile groundwork:dev "$P/plans/notes.md" Write)"
WORK_KEEP="$WORK"; WORK="$RWORK"; new_project r62b; WORK="$WORK_KEEP"
rchk allow "6.2 no active work: dev edits a plan file" "$(rfile groundwork:dev "$P/$PLAN_REL")"

# 6.3 Tester không sửa code
role_project r63
VER_REL="${PLAN_REL%.md}-verification.md"
rchk allow "6.3 tester: Write the verification file" "$(rfile groundwork:tester "$P/$VER_REL" Write)"
rchk allow "6.3 tester: Write a role-play report"    "$(rfile groundwork:tester "$P/role-play-reports/2026-08-26-1500-x.md" Write)"
rchk allow "6.3 tester: Write in a temp folder"      "$(rfile groundwork:tester "/tmp/gw-test/body.json" Write)"
rchk block "6.3 tester: Edit code"                   "$(rfile groundwork:tester "$P/src/app.js")" "never changes code"
rchk block "6.3 tester: Write a new source file"     "$(rfile groundwork:tester "$P/src/new.js" Write)"
rchk block "6.3 tester: sed -i a tracked file"       "$(rbash groundwork:tester "sed -i 's/1/2/' src/app.js")" "tracked by git"
rchk block "6.3 tester: redirect into a tracked file" "$(rbash groundwork:tester 'echo x > src/app.js')"
rchk block "6.3 tester: rm -rf src"                  "$(rbash groundwork:tester 'rm -rf src')"
rchk block "6.3 tester: git checkout a path"         "$(rbash groundwork:tester 'git checkout -- src/app.js')"
rchk block "6.3 tester: git reset --hard"            "$(rbash groundwork:tester 'git reset --hard HEAD')" "working tree"
rchk block "6.3 tester: git stash"                   "$(rbash groundwork:tester 'git stash')"
rchk allow "6.3 tester: curl and a new untracked file" "$(rbash groundwork:tester 'curl -i localhost:3000/x > out.txt; cp .env.example .env; mkdir -p tmp')"
rchk allow "6.3 tester: start the system"            "$(rbash groundwork:tester 'docker compose up -d && npm run seed')"
rchk allow "6.3 tester: write the verification file from Bash" "$(rbash groundwork:tester "cat > $VER_REL <<'EOF'
# Verification
EOF")"
rchk allow "6.3 dev: sed -i a tracked file"          "$(rbash groundwork:dev "sed -i 's/1/2/' src/app.js")"

# 6.4 Giới hạn số lần chạy tester cho một plan
role_project r64
RUNS="$P/plans/.groundwork-log/.tester-runs"
for i in 1 2 3 4; do rchk allow "6.4 tester run $i" "$(ragent "" groundwork:tester)"; done
lchk "6.4 four runs recorded for the plan" "$([ "$(grep -c "$PLAN_REL" "$RUNS" 2>/dev/null)" = 4 ]; echo $?)" "$(cat "$RUNS" 2>/dev/null)"
rchk block "6.4 tester run 5: hard stop" "$(ragent "" groundwork:tester)" "hard stop"
rchk block "6.4 tester run 5, bare agent name" "$(ragent "" tester)" "report to the user"
lchk "6.4 a blocked run is not recorded" "$([ "$(grep -c "$PLAN_REL" "$RUNS")" = 4 ]; echo $?)" ""
rchk allow "6.4 a role-play run is not counted or blocked" "$(ragent "" groundwork:tester 'Role-play the customer flows of this plan.')"
rchk allow "6.4 dev is not limited"                 "$(ragent "" groundwork:dev)"
out="$(printf '%s' "$(ragent "" groundwork:tester)" | GROUNDWORK_MAX_VERIFY=6 bash "$ROLES" 2>&1)"; c=$?
lchk "6.4 GROUNDWORK_MAX_VERIFY raises the limit" "$([ $c -eq 0 ]; echo $?)" "exit $c: $out"
printf 'plan: plans/2026-09-01-0900-other.md\ntest-plan: plans/2026-09-01-0900-other-test-plan.md\n' > "$P/plans/.groundwork-active"
rchk allow "6.4 another plan starts from zero" "$(ragent "" groundwork:tester)"
check block "6.4 the model cannot reset the counter (log guard)" "$(bash_in 'rm plans/.groundwork-log/.tester-runs')"
WORK_KEEP="$WORK"; WORK="$RWORK"; new_project r64b; WORK="$WORK_KEEP"
rchk allow "6.4 no active work: not counted" "$(ragent "" groundwork:tester)"
lchk "6.4 no active work: nothing written" "$([ ! -e "$P/plans/.groundwork-log" ]; echo $?)" ""

# 6.5 dev có giới hạn số lượt
r="$(awk 'NR==1 && /^---$/ {f=1; next} f && /^---$/ {exit} f' "$HOOKS/../agents/dev.md" | grep -c '^maxTurns: 150$')"
lchk "6.5 agents/dev.md has maxTurns: 150" "$([ "$r" = 1 ]; echo $?)" ""

# 6.6 Không xóa marker khi chưa có report
role_project r66
for a in "" groundwork:dev; do
  rchk block "6.6 '${a:-main}': rm the marker, no report"     "$(rbash "$a" 'rm plans/.groundwork-active')" "report"
  rchk block "6.6 '${a:-main}': rm -f with a glob"            "$(rbash "$a" 'rm -f plans/.groundwork-a*')"
  rchk block "6.6 '${a:-main}': mv the marker away"           "$(rbash "$a" 'mv plans/.groundwork-active /tmp/x')"
done
rchk allow "6.6 rewriting the marker is allowed"   "$(rbash "" "printf 'plan: $PLAN_REL\n' > plans/.groundwork-active")"
rchk allow "6.6 other commands are untouched"      "$(rbash "" 'rm -rf node_modules && npm test')"
printf '# Report\n' > "$P/${PLAN_REL%.md}-report.md"
rchk allow "6.6 rm the marker once the report exists" "$(rbash "" 'rm plans/.groundwork-active')"

# 6.7 Tắt được, và không có jq thì không làm gì
role_project r67
out="$(printf '%s' "$(rfile groundwork:ba "$P/src/app.js")" | GROUNDWORK_ROLE_LIMITS=0 bash "$ROLES" 2>&1)"; c=$?
lchk "6.7 GROUNDWORK_ROLE_LIMITS=0: exit 0, silent" "$([ $c -eq 0 ] && [ -z "$out" ]; echo $?)" "exit $c: $out"
r="$(jq -r '[.hooks.PreToolUse[] | select(.matcher | test("Agent")) | .hooks[].command | select(test("roles\\.sh"))] | length' "$HOOKS/hooks.json" 2>/dev/null)"
lchk "6.7 hooks.json registers roles.sh for file tools, Bash and Agent" "$([ "${r:-0}" -ge 1 ]; echo $?)" "found $r"

# ---- code map (code-map.sh) ----
echo "== code map: the application layer as files, functions and imports"
CODEMAP="$HOOKS/code-map.sh"
map_of() { tail -n +6 "$1/.groundwork/code-map.md" 2>/dev/null; }
mhas() { case "$(map_of "$1")" in *"$2"*) return 0 ;; *) return 1 ;; esac; }

# 1.1 Rust: methods carry their type, imports from the project only, the test module is left out
M="$WORK/map-rs"; mkdir -p "$M/.groundwork" "$M/src/application/invoice"
printf 'language=rust\nsrc=src\n' > "$M/.groundwork/layers"
cat > "$M/src/application/invoice/invoice_usecase.rs" <<'EOF'
use crate::common::ports::Mail;
use crate::shared::{
    overdue::is_overdue,
    money,
};
use std::sync::Arc;
use super::dto::InvoiceDto;

pub struct InvoiceUsecase<M: Mail> { mail: M }

impl<M: Mail> InvoiceUsecase<M> {
    pub fn new(mail: M) -> Self { Self { mail } }

    pub async fn create_invoice(&self, dto: InvoiceDto) -> Result<(), Error> {
        fn inner_helper() {}
        Ok(())
    }
    pub(crate) async fn send_reminder(
        &self,
    ) {}
}

pub trait Clock {
    fn now(&self) -> u64;
}

fn total(lines: &[u32]) -> u32 { 0 }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn creates() {}
}
EOF
printf 'pub mod invoice_usecase;\n' > "$M/src/application/invoice/mod.rs"
printf 'notes\n' > "$M/src/application/invoice/read me.txt"
out="$(bash "$CODEMAP" "$M" 2>&1)"; c=$?
lchk "map 1.1 rust: exit 0 and the path with counts" "$([ $c -eq 0 ] && [ "$out" = "$M/.groundwork/code-map.md (3 files, 5 functions)" ]; echo $?)" "exit $c: $out"
want='## src/application/invoice/invoice_usecase.rs
uses: common::ports::Mail, shared::{overdue::is_overdue, money}, super::dto::InvoiceDto
12 InvoiceUsecase::new
14 InvoiceUsecase::create_invoice
18 InvoiceUsecase::send_reminder
24 Clock::now
27 total
## src/application/invoice/mod.rs
## src/application/invoice/read me.txt'
lchk "map 1.1 rust: functions with lines, project imports, no test module, other files listed" "$([ "$(map_of "$M")" = "$want" ]; echo $?)" "$(map_of "$M")"
lchk "map 1.1 header names the application folder" "$(head -1 "$M/.groundwork/code-map.md" | grep -qx '# Code map: src/application'; echo $?)" ""

# 1.2 TypeScript: class methods, arrow properties, top-level functions; relative imports resolved; spec files out
M="$WORK/map-ts"; mkdir -p "$M/.groundwork" "$M/src/application/member/dto"
printf 'language=typescript\nframework=nestjs\nsrc=src\n' > "$M/.groundwork/layers"
cat > "$M/src/application/member/member.service.ts" <<'EOF'
import { Injectable } from '@nestjs/common';
import { MailPort } from '../../common/ports/mail.port';
import {
  MemberRepository,
  Other,
} from '../../infrastructure/db/member.repository';
import { Thing } from '@/shared/thing';

@Injectable()
export class MemberService {
  constructor(
    private readonly repo: MemberRepository,
    private readonly mail: MailPort,
  ) {}

  @Trace()
  async register(dto: RegisterDto): Promise<Member> {
    if (dto.x) {
      this.repo.save(dto);
    }
    return this.repo.find(1);
  }

  private static normalize<T>(email: T): T {
    return email;
  }

  get(id: string) { return this.repo.find(id); }

  handle = async (evt: Event) => {
    await this.mail.send(evt);
  };

  abstract nope(): void;
}

export function helper(a: number) { return a; }
export const toDto = (m: Member): Dto => ({ id: m.id });
export const LIMIT = 5;
export default async function main() {}
EOF
printf 'export class RegisterDto {\n  email: string;\n}\n' > "$M/src/application/member/dto/register.dto.ts"
printf 'it("x", () => {});\n' > "$M/src/application/member/member.service.spec.ts"
bash "$CODEMAP" "$M" >/dev/null 2>&1
want='## src/application/member/dto/register.dto.ts
## src/application/member/member.service.ts
uses: src/common/ports/mail.port, src/infrastructure/db/member.repository, @/shared/thing
17 MemberService.register
24 MemberService.normalize
28 MemberService.get
30 MemberService.handle
37 helper
38 toDto
40 main'
lchk "map 1.2 typescript: methods, arrow properties, functions, resolved imports, no spec file" "$([ "$(map_of "$M")" = "$want" ]; echo $?)" "$(map_of "$M")"

# 1.3 Go: receivers, generics, imports of the module only, _test.go out; folder from code-map.conf
M="$WORK/map-go"; mkdir -p "$M/.groundwork" "$M/internal/app/order"
printf '# where the use cases live\napp = internal/app  # confirmed by the user\n' > "$M/.groundwork/code-map.conf"
printf 'module github.com/acme/shop\n\ngo 1.22\n' > "$M/go.mod"
cat > "$M/internal/app/order/service.go" <<'EOF'
package order

import (
	"context"

	"github.com/acme/shop/internal/ports"
	repo "github.com/acme/shop/internal/infra/pg"
	"github.com/google/uuid"
)

type Service struct{ r ports.Repo }

func NewService(r ports.Repo) *Service { return &Service{r: r} }

func (s *Service) Create(ctx context.Context) error {
	x := func() {}
	x()
	return nil
}

func (s Service) get(id string) {}

func Map[T any](xs []T) []T { return xs }
EOF
printf 'package order\nfunc TestX(t *testing.T) {}\n' > "$M/internal/app/order/service_test.go"
bash "$CODEMAP" "$M" >/dev/null 2>&1
want='## internal/app/order/service.go
uses: internal/ports, internal/infra/pg
13 NewService
15 Service.Create
21 Service.get
23 Map'
lchk "map 1.3 go: receivers, generics, module imports, no _test.go, app= from code-map.conf" "$([ "$(map_of "$M")" = "$want" ]; echo $?)" "$(map_of "$M")"

# 2.1 code-map.conf wins over layers; app=none means no map
M="$WORK/map-conf"; mkdir -p "$M/.groundwork" "$M/src/application" "$M/core/usecases"
printf 'language=rust\nsrc=src\n' > "$M/.groundwork/layers"
printf 'fn a() {}\n' > "$M/src/application/a.rs"; printf 'fn b() {}\n' > "$M/core/usecases/b.rs"
printf 'app=core/usecases/\n' > "$M/.groundwork/code-map.conf"
bash "$CODEMAP" "$M" >/dev/null 2>&1
lchk "map 2.1 code-map.conf wins over .groundwork/layers" "$(mhas "$M" '## core/usecases/b.rs' && ! mhas "$M" 'a.rs'; echo $?)" "$(map_of "$M")"
rm -f "$M/.groundwork/code-map.md"; printf 'app=none\n' > "$M/.groundwork/code-map.conf"
out="$(bash "$CODEMAP" "$M" 2>&1)"; c=$?
lchk "map 2.1 app=none: exit 0, nothing written" "$([ $c -eq 0 ] && [ -z "$out" ] && [ ! -e "$M/.groundwork/code-map.md" ]; echo $?)" "exit $c: $out"

# 2.2 No config: an error when asked by hand, silent as a hook; a bad folder is refused
M="$WORK/map-none"; mkdir -p "$M/src"
out="$(bash "$CODEMAP" "$M" 2>&1)"; c=$?
lchk "map 2.2 no config, by hand: exit 1 and says what to write" "$([ $c -eq 1 ] && case "$out" in *"app=<application folder>"*) true ;; *) false ;; esac; echo $?)" "exit $c: $out"
out="$(jq -nc --arg c "$M" '{cwd:$c}' | bash "$CODEMAP" 2>&1)"; c=$?
lchk "map 2.2 no config, as a hook: exit 0, silent, no .groundwork folder" "$([ $c -eq 0 ] && [ -z "$out" ] && [ ! -e "$M/.groundwork" ]; echo $?)" "exit $c: $out"
mkdir -p "$M/.groundwork"; printf 'app=../elsewhere\n' > "$M/.groundwork/code-map.conf"
out="$(bash "$CODEMAP" "$M" 2>&1)"; c=$?
lchk "map 2.2 a folder outside the project is refused" "$([ $c -eq 1 ] && [ ! -e "$M/.groundwork/code-map.md" ]; echo $?)" "exit $c: $out"
printf 'app=src/missing\n' > "$M/.groundwork/code-map.conf"
out="$(bash "$CODEMAP" "$M" 2>&1)"; c=$?
lchk "map 2.2 a folder that does not exist: exit 1" "$([ $c -eq 1 ] && case "$out" in *"not found: src/missing"*) true ;; *) false ;; esac; echo $?)" "exit $c: $out"

# 3.1 Hook mode: from a subfolder it finds the project above; from above several services it maps each
M="$WORK/map-rs"; rm -f "$M/.groundwork/code-map.md"
out="$(jq -nc --arg c "$M/src/application/invoice" '{cwd:$c}' | bash "$CODEMAP" 2>&1)"; c=$?
lchk "map 3.1 hook from a subfolder: prints the map path of the project above" "$([ $c -eq 0 ] && [ "$out" = "$M/.groundwork/code-map.md" ] && [ -s "$M/.groundwork/code-map.md" ]; echo $?)" "exit $c: $out"
MM="$WORK/map-mono"; mkdir -p "$MM/services/a/.groundwork" "$MM/services/a/src/application" "$MM/services/b/.groundwork" "$MM/services/b/app" "$MM/node_modules/x/.groundwork"
printf 'src=src\n' > "$MM/services/a/.groundwork/layers"; printf 'fn a() {}\n' > "$MM/services/a/src/application/a.rs"
printf 'app=app\n' > "$MM/services/b/.groundwork/code-map.conf"; printf 'package b\nfunc B() {}\n' > "$MM/services/b/app/b.go"
printf 'app=.\n' > "$MM/node_modules/x/.groundwork/code-map.conf"
out="$(jq -nc --arg c "$MM" '{cwd:$c}' | bash "$CODEMAP" 2>&1)"
lchk "map 3.1 hook above two services: one map each, node_modules ignored" "$([ "$out" = "$MM/services/a/.groundwork/code-map.md
$MM/services/b/.groundwork/code-map.md" ]; echo $?)" "$out"
out="$(jq -nc --arg c "$MM" '{cwd:$c}' | bash "$CODEMAP" --quiet 2>&1)"
lchk "map 3.1 --quiet prints nothing" "$([ -z "$out" ]; echo $?)" "$out"

# 3.2 The map follows the code, and an unchanged map is not rewritten
M="$WORK/map-rs"
bash "$CODEMAP" --quiet "$M"; touch -t 202001010000 "$M/.groundwork/code-map.md"
bash "$CODEMAP" --quiet "$M"
lchk "map 3.2 unchanged code: the map file is left alone" "$([ -z "$(find "$M/.groundwork/code-map.md" -newermt '2021-01-01' 2>/dev/null)" ]; echo $?)" ""
printf 'pub fn void_invoice() {}\n' > "$M/src/application/invoice/void.rs"
bash "$CODEMAP" --quiet "$M"
lchk "map 3.2 a new file with a function appears" "$(mhas "$M" '## src/application/invoice/void.rs
1 void_invoice'; echo $?)" "$(map_of "$M")"
rm "$M/src/application/invoice/void.rs"; bash "$CODEMAP" --quiet "$M"
lchk "map 3.2 a deleted file disappears" "$(! mhas "$M" 'void.rs'; echo $?)" ""

# 3.3 Switch, other awk, and the hook registration
rm -f "$M/.groundwork/code-map.md"
out="$(GROUNDWORK_CODE_MAP=0 bash "$CODEMAP" "$M" 2>&1)"; c=$?
lchk "map 3.3 GROUNDWORK_CODE_MAP=0: exit 0, silent, nothing written" "$([ $c -eq 0 ] && [ -z "$out" ] && [ ! -e "$M/.groundwork/code-map.md" ]; echo $?)" "exit $c: $out"
bash "$CODEMAP" --quiet "$M"; ref="$(map_of "$M")"
for aw in mawk gawk busybox; do
  command -v "$aw" >/dev/null 2>&1 || continue
  AB="$WORK/awk-$aw"; mkdir -p "$AB"
  if [ "$aw" = busybox ]; then printf '#!/bin/sh\nexec busybox awk "$@"\n' > "$AB/awk"; chmod +x "$AB/awk"; else ln -s "$(command -v "$aw")" "$AB/awk"; fi
  for mm in map-rs map-ts map-go; do
    before="$(map_of "$WORK/$mm")"; rm -f "$WORK/$mm/.groundwork/code-map.md"
    PATH="$AB:$PATH" bash "$CODEMAP" --quiet "$WORK/$mm"
    lchk "map 3.3 same map with $aw ($mm)" "$([ -n "$before" ] && [ "$(map_of "$WORK/$mm")" = "$before" ]; echo $?)" "$(map_of "$WORK/$mm" | head -5)"
  done
done
r="$(jq -r '[.hooks.SubagentStop[].hooks[].command | select(test("code-map\\.sh"))] | length' "$HOOKS/hooks.json" 2>/dev/null)"
lchk "map 3.3 hooks.json runs code-map.sh when an agent finishes" "$([ "${r:-0}" -ge 1 ]; echo $?)" "found $r"

# 4.1 Session start: rebuilds the map and says where it is; without a map it gives the command
M="$WORK/map-rs"; rm -f "$M/.groundwork/code-map.md"
o="$(jq -nc --arg c "$M" '{hook_event_name:"SessionStart", source:"startup", cwd:$c}' | bash "$SESSION" 2>&1)"
lchk "map 4.1 session start builds the map and names its path" "$([ -s "$M/.groundwork/code-map.md" ] && case "$o" in *"Code map: the application layer"*"$M/.groundwork/code-map.md"*"never evidence"*) true ;; *) false ;; esac; echo $?)" "$(printf '%s' "$o" | tail -4)"
case "$SOUT" in *"Code map: none for this folder yet"*"$HOOKS/code-map.sh\" <project folder>"*) r=0 ;; *) r=1 ;; esac
lchk "map 4.1 no map: session start gives the command to build one" "$r" "$(printf '%s' "$SOUT" | tail -2)"

# ---- Windows drive paths (lib.sh) ----
echo "== Windows drive paths: read as Git Bash writes them"
lib() { ( . "$HOOKS/lib.sh"; "$@" ); }
leq() { # leq NAME GOT WANT
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: $1"; printf '  got:  %s\n  want: %s\n' "$2" "$3"; fi
}
leq "win 1.1 gw_posix: backslashes"        "$(lib gw_posix 'D:\du-an\plans\a.md')" '/d/du-an/plans/a.md'
leq "win 1.1 gw_posix: forward slashes"    "$(lib gw_posix 'D:/du-an/plans/a.md')" '/d/du-an/plans/a.md'
leq "win 1.1 gw_posix: a bare drive"       "$(lib gw_posix 'C:')" '/c'
leq "win 1.1 gw_posix: a POSIX path stays" "$(lib gw_posix '/home/x/a.md')" '/home/x/a.md'
leq "win 1.1 gw_posix: a relative path stays" "$(lib gw_posix 'src/a.rs')" 'src/a.rs'
leq "win 1.1 gw_posix: a name with a colon stays" "$(lib gw_posix 'a:b')" 'a:b'
leq "win 1.1 gw_norm: drive path with .."  "$(lib gw_norm 'D:\proj\src\..\plans')" '/d/proj/plans'
leq "win 1.1 gw_resolve: absolute drive path is not joined to the base" "$(lib gw_resolve 'D:\proj\plans\a.md' 'D:\proj')" '/d/proj/plans/a.md'
leq "win 1.1 gw_resolve: relative to a drive base" "$(lib gw_resolve 'plans\a.md' 'D:\proj')" '/d/proj/plans/a.md'
leq "win 1.1 the drive form of the temp folder is the same place as /tmp" "$( . "$HOOKS/lib.sh"; GW_TMP_WIN=/c/Users/me/Temp; gw_norm 'C:\Users\me\Temp\x\plans')" '/tmp/x/plans'
leq "win 1.1 a folder that only starts like the temp folder is left alone" "$( . "$HOOKS/lib.sh"; GW_TMP_WIN=/c/Users/me/Temp; gw_norm 'C:\Users\me\Temporary\x')" '/c/Users/me/Temporary/x'
leq "win 1.1 gw_resolve: POSIX unchanged"  "$(lib gw_resolve 'plans/a.md' '/home/x')" '/home/x/plans/a.md'

# 1.2 A backslash inside double quotes is kept, as in Bash
toks() { ( . "$HOOKS/lib.sh"; HD_BODY=""; gw_tokenize "$1"; for t in "${TOKS[@]}"; do printf '[%s]' "$t"; done ); }
leq 'win 1.2 "C:\a\plans" keeps its backslashes' "$(toks 'rm -rf "C:\a\plans"')" '[rm][-rf][C:\a\plans]'
leq 'win 1.2 escapes Bash knows are still removed' "$(toks 'echo "a\"b\$c\\d\`e"')" '[echo][a"b$c\d`e]'
leq 'win 1.2 a line continuation in quotes joins' "$(toks 'echo "a\
b"')" '[echo][ab]'
leq "win 1.2 single quotes keep everything" "$(toks "rm -rf 'D:\\x\\plans'")" '[rm][-rf][D:\x\plans]'

# 1.3 CRLF from jq does not reach the hooks
r=0; for f in check-evidence guard layers log permissions roles; do grep -q "jq -r \"\$1\" 2>/dev/null | tr -d '\\\\r'" "$HOOKS/$f.sh" || { r=1; echo "  $f.sh: jqr keeps \\r"; }; done
lchk "win 1.3 jqr strips carriage returns in the six hooks" "$r" ""

# 1.4 Session start warns when the hooks can't work
WM="$WORK/warn"; mkdir -p "$WM/plans" "$WORK/elsewhere"; printf 'plan: x\n' > "$WM/plans/.groundwork-active"
o="$(cd "$WM" && jq -nc --arg c "$WORK/elsewhere" '{hook_event_name:"SessionStart", source:"startup", cwd:$c}' | CLAUDE_PROJECT_DIR= bash "$SESSION" 2>&1)"
case "$o" in *"groundwork WARNING: work is in progress in $WM"*"nothing is logged or checked"*) r=0 ;; *) r=1 ;; esac
lchk "win 1.4 marker here but not found from the hook's cwd: a warning" "$r" "$(printf '%s' "$o" | tail -3)"
o="$(cd "$WM" && jq -nc --arg c "$WM" '{hook_event_name:"SessionStart", source:"startup", cwd:$c}' | bash "$SESSION" 2>&1)"
case "$o" in *"groundwork WARNING"*) r=1 ;; *) r=0 ;; esac
lchk "win 1.4 marker found: no warning" "$r" "$(printf '%s' "$o" | grep WARNING)"
case "$SOUT" in *"groundwork WARNING"*) r=1 ;; *) r=0 ;; esac
lchk "win 1.4 no work in progress: no warning" "$r" ""

# 2.x The hooks against real drive paths. Needs Windows (Git Bash): elsewhere D:\... names no real folder.
if command -v cygpath >/dev/null 2>&1; then
  echo "== Windows drive paths: the hooks (Windows only)"
  wp() { cygpath -w "$1"; }
  role_project w21; PU="$P"; PW="$(wp "$P")"; PMX="$(cygpath -m "$P")"
  P="$PW"
  rchk allow "win 2.1 tester: Write the verification file" "$(rfile groundwork:tester "$(wp "$PU/${PLAN_REL%.md}-verification.md")" Write)"
  rchk block "win 2.1 tester: Edit code"                   "$(rfile groundwork:tester "$(wp "$PU/src/app.js")")" "never changes code"
  rchk allow "win 2.1 tester: Write in the temp folder"    "$(rfile groundwork:tester "$(cygpath -w /tmp)\\gw-test\\body.json" Write)"
  rchk block "win 2.2 dev: Edit the plan"                  "$(rfile groundwork:dev "$(wp "$PU/$PLAN_REL")")" "Only the coordinator"
  check block "win 2.2 Write into the command log"         "$(write_in "$PW\\plans\\.groundwork-log\\x.json")"
  check block "win 2.3 rm -rf plans: /d/..."               "$(bash_in "rm -rf $PU/plans")"
  check block "win 2.3 rm -rf plans: D:/..."               "$(bash_in "rm -rf $PMX/plans")"
  check block "win 2.3 rm -rf plans: 'D:\\...'"            "$(bash_in "rm -rf '$PW\\plans'")"
  check block "win 2.3 rm -rf plans: \"D:\\...\""          "$(bash_in "rm -rf \"$PW\\plans\"")"
  check block "win 2.3 rm -rf plans: relative"             "$(bash_in 'rm -rf plans')"
  layer_project w24 dirty script
  run_layers "$(post_tool Edit "$(wp "$P/src/controllers/health/routes/health_route.rs")" "$(wp "$P")")"
  lchk "win 2.4 layer check runs on a drive path: exit 2 with the reason" "$([ "$LRC" -eq 2 ] && case "$LOUT" in *"may use only infrastructure/http/"*) true ;; *) false ;; esac; echo $?)" "exit $LRC: $LOUT"
  new_project w25 marker; PU="$P"
  post_ok 'curl -i localhost/x' 'HTTP/1.1 200 OK' "$(wp "$PU")" | bash "$LOGGER" >/dev/null
  n="$(ls "$PU/plans/.groundwork-log" 2>/dev/null | grep -c '\.json$')"
  lchk "win 2.5 a Bash command gets one log entry" "$([ "$n" = 1 ]; echo $?)" "$n entries"
else
  echo "== Windows drive paths: the hook cases (2.x) need Windows, skipped here"
fi

echo
echo "passed: $PASS  failed: $FAIL"
[ $FAIL -eq 0 ]
