#!/usr/bin/env bash
# Tests for the groundwork hooks. Run: bash plugins/groundwork/hooks/tests/run.sh
# Feeds PreToolUse JSON to guard.sh against throwaway project folders and checks allow (exit 0) or block (exit 2),
# then tests the command logger (log.sh) and the evidence check (check-evidence.sh).

HOOKS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$HOOKS/guard.sh"
APPROVE="$HOOKS/approve.sh"
LOGGER="$HOOKS/log.sh"
CHECKER="$HOOKS/check-evidence.sh"
command -v jq >/dev/null || { echo "jq is required to run these tests"; exit 1; }

PASS=0; FAIL=0
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
unset CLAUDE_PROJECT_DIR
export CLAUDE_PLUGIN_ROOT="$(dirname "$HOOKS")"

PLAN_REL="plans/2026-08-26-1430-add-retry.md"
TP_REL="plans/2026-08-26-1430-add-retry-test-plan.md"

# new_project NAME [marker] -> creates $WORK/NAME with a plan, a test plan and some code; sets P
new_project() {
  P="$WORK/$1"
  mkdir -p "$P/plans" "$P/src"
  printf '# Plan: add retry\n\n## Tasks\n\n### Task 1: retry\n' > "$P/$PLAN_REL"
  printf '# Test Plan: add retry\nPlan: %s\n\n## Task 1: retry\n\n### 1.1 retries once\n' "$PLAN_REL" > "$P/$TP_REL"
  printf 'console.log(1)\n' > "$P/src/app.js"
  if [ "$2" = marker ]; then
    printf 'plan: %s\ntest-plan: %s\n' "$PLAN_REL" "$TP_REL" > "$P/plans/.groundwork-active"
  fi
}

approve() { (cd "$P" && bash "$APPROVE" "$TP_REL") >/dev/null 2>"$WORK/approve.err"; }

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
        *STOP.*"Tell the user"*) ;;
        *) FAIL=$((FAIL + 1)); PASS=$((PASS - 1)); echo "FAIL: $2 (block message lacks the STOP instruction)"; return ;;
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

echo "== no marker: hooks do nothing"
new_project nomarker
check allow "edit code"            "$(edit_in "$P/src/app.js")"
check allow "write code"           "$(write_in "$P/src/new.js")"
check allow "bash redirect"        "$(bash_in 'echo hi > src/x.js')"
check allow "bash rm -rf src"      "$(bash_in 'rm -rf src')"
check allow "status line"          "$(edit_in "$P/$TP_REL" "x" "Status: approved")"
check allow "other tool"           "$(input Read '{"file_path":"/etc/passwd"}')"

echo "== marker, test plan not approved"
new_project unapproved marker
check block "Edit code"                   "$(edit_in "$P/src/app.js")"
check block "Write new code file"         "$(write_in "$P/src/new.js")"
check block "Write relative path"         "$(write_in "src/new.js")"
check block "Write root file"             "$(write_in "$P/package.json")"
check block "MultiEdit code"              "$(input MultiEdit "$(jq -nc --arg f "$P/src/app.js" '{file_path:$f, edits:[{old_string:"a",new_string:"b"}]}')")"
check block "NotebookEdit code"           "$(input NotebookEdit "$(jq -nc --arg f "$P/nb.ipynb" '{notebook_path:$f, new_source:"x"}')")"
check block "Edit code from subfolder cwd" "$(input Edit "$(jq -nc --arg f "../src/app.js" '{file_path:$f, old_string:"a", new_string:"b"}')" "$P/src")"
check allow "Edit test plan"              "$(edit_in "$P/$TP_REL")"
check allow "Edit plan"                   "$(edit_in "$P/$PLAN_REL")"
check allow "Write new file in plans/"    "$(write_in "$P/plans/2026-08-26-1430-add-retry-verification.md")"
check allow "Write outside project"       "$(write_in "$WORK/elsewhere/file.txt")"
check_msg "block message gives approve command" "$(edit_in "$P/src/app.js")" "! bash \"$CLAUDE_PLUGIN_ROOT/hooks/approve.sh\" \"$P/$TP_REL\""
check_msg "block message says not to work around" "$(edit_in "$P/src/app.js")" "Do not try to get around this block"

echo "== Bash heuristics, not approved"
check block "redirect >"                  "$(bash_in 'echo x > src/a.js')"
check block "redirect >> abs"             "$(bash_in "echo x >> $P/src/a.js")"
check block "redirect 2>"                 "$(bash_in 'node build.js 2> build.log')"
check block "&> redirect"                 "$(bash_in 'make &> out.txt')"
check block "heredoc into file"           "$(bash_in "cat > src/a.js <<'EOF'
const a = 1;
EOF")"
check block "tee"                         "$(bash_in 'echo x | tee -a src/a.js')"
check block "sed -i"                      "$(bash_in "sed -i 's/a/b/' src/app.js")"
check block "sed -i.bak -e"               "$(bash_in "sed -i.bak -e 's/a/b/' src/app.js")"
check block "BSD sed -i ''"               "$(bash_in "sed -i '' 's/a/b/' src/app.js")"
check block "perl -pi -e"                 "$(bash_in "perl -pi -e 's/a/b/' src/app.js")"
check block "cp into code"                "$(bash_in 'cp /tmp/x.js src/x.js')"
check block "cp into existing dir"        "$(bash_in 'cp /tmp/x.js src')"
check block "mv code"                     "$(bash_in 'mv src/app.js src/main.js')"
check block "rm code"                     "$(bash_in 'rm src/app.js')"
check block "rm -rf glob"                 "$(bash_in 'rm -rf src/*')"
check block "touch"                       "$(bash_in 'touch src/new.js')"
check block "mkdir"                       "$(bash_in 'mkdir -p src/lib')"
check block "dd of="                      "$(bash_in 'dd if=/dev/zero of=src/blob bs=1 count=1')"
check block "after cd"                    "$(bash_in 'cd src && echo x > a.js')"
check block "bash -c wrapper"             "$(bash_in "bash -c 'echo x > src/a.js'")"
check block "subshell"                    "$(bash_in '(cd src; rm app.js)')"
check block "env prefix + sudo"           "$(bash_in 'FOO=1 sudo tee src/a.js < /dev/null')"
check block "python -c write"             "$(bash_in "python3 -c \"open('src/a.py','w').write('x')\"")"
check block "node -e writeFileSync"       "$(bash_in "node -e \"require('fs').writeFileSync('src/a.js','x')\"")"
check block "python heredoc write"        "$(bash_in "python3 - <<'EOF'
open('src/a.py', 'w').write('x')
EOF")"
check block "bash heredoc rm"             "$(bash_in "bash <<'EOF'
rm -rf src
EOF")"
check block "git checkout -- file"        "$(bash_in 'git checkout -- src/app.js')"
check block "git restore"                 "$(bash_in 'git restore src/app.js')"
check block "git stash"                   "$(bash_in 'git stash')"
check block "git reset --hard"            "$(bash_in 'git reset --hard HEAD~1')"
check block "git apply"                   "$(bash_in 'git apply fix.patch')"
check block "find -delete"                "$(bash_in 'find src -name "*.js" -delete')"
check block "xargs rm"                    "$(bash_in 'ls src | xargs rm')"
check block "write via variable path"     "$(bash_in 'echo x > "$OUT/a.js"')"
check block "run a script from plans/"      "$(bash_in 'bash plans/fix.sh')"
check block "exec a script from plans/"     "$(bash_in './plans/fix.sh')"
check block "python script from plans/"     "$(bash_in 'python3 plans/fix.py')"
check allow "redirect into plans/"        "$(bash_in 'echo x >> plans/notes.md')"
check allow "redirect to /dev/null"       "$(bash_in 'npm test > /dev/null 2>&1')"
check allow "redirect to /tmp"            "$(bash_in 'npm test > /tmp/out.txt 2>&1')"
check allow "redirect to \$TMPDIR"        "$(bash_in 'npm test > "$TMPDIR/out.txt"')"
check allow "fd dup >&2"                  "$(bash_in 'echo oops >&2')"
check allow "test run"                    "$(bash_in 'npm test -- --watch=false')"
check allow "pytest"                      "$(bash_in 'python3 -m pytest -q tests/')"
check allow "python script"               "$(bash_in 'python3 scripts/check.py')"
check allow "python -c read only"         "$(bash_in "python3 -c \"import json; print(json.load(open('package.json')))\"")"
check allow "read-only pipeline"          "$(bash_in 'grep -rn "retry" src | sort | head -20')"
check allow "cat file"                    "$(bash_in 'cat src/app.js')"
check allow "quoted > in argument"        "$(bash_in 'grep -n "a > b" src/app.js')"
check allow "comparison in awk"           "$(bash_in "awk '\$1 > 3' src/app.js")"
check allow "sed without -i"              "$(bash_in "sed -n '1,5p' src/app.js")"
check allow "git status/diff/log"         "$(bash_in 'git status && git diff && git log --oneline -5')"
check allow "git checkout -b"             "$(bash_in 'git checkout -b feature/retry')"
check allow "date for plan name"          "$(bash_in 'date +%Y-%m-%d-%H%M')"
check allow "mkdir plans"                 "$(bash_in 'mkdir -p plans')"
check allow "cp to plans"                 "$(bash_in 'cp /tmp/x.md plans/x.md')"
check allow "heredoc into plans"          "$(bash_in "cat > plans/notes.md <<'EOF'
rm -rf src
echo x > src/a.js
EOF")"
check allow "comment with >"              "$(bash_in 'ls # > src/a.js')"

echo "== self-approval is blocked"
check block "Edit adds Status: approved"      "$(edit_in "$P/$TP_REL" "Plan: x" "Plan: x

Status: approved")"
check block "Edit adds **Status:** Approved"  "$(edit_in "$P/$TP_REL" "Plan: x" "**Status:** Approved")"
check block "Write test plan with status"     "$(write_in "$P/$TP_REL" "# Test Plan
Status: approved
")"
check allow "Edit keeps existing status"      "$(edit_in "$P/plans/other.md" "Status: approved, x" "Status: approved, y")"
check block "Edit approval file"              "$(edit_in "$P/plans/.groundwork-approved")"
check block "Write approval file"             "$(write_in "$P/plans/.groundwork-approved" "test-plan: x")"
check block "Bash writes approval file"       "$(bash_in 'echo x > plans/.groundwork-approved')"
check block "Bash reads approval file"        "$(bash_in 'cat plans/.groundwork-approved')"
check block "Bash runs approve script"        "$(bash_in "bash $CLAUDE_PLUGIN_ROOT/hooks/approve.sh $TP_REL")"
check block "Bash runs approve.sh by name"    "$(bash_in "./approve.sh $TP_REL")"
check block "Bash sed Status approved"        "$(bash_in "sed -i 's/Status: draft/Status: approved/' $TP_REL")"
check block "Bash echo Status approved"       "$(bash_in "echo 'Status: approved' >> $TP_REL")"
check block "Bash python Status approved"     "$(bash_in "python3 -c \"p='$TP_REL'; open(p,'a').write('Status: approved')\"")"
check allow "Bash grep for status"            "$(bash_in "grep -n 'Status: approved' $TP_REL")"

echo "== marker cannot be removed or rewritten before approval"
check block "rm marker"                       "$(bash_in 'rm plans/.groundwork-active')"
check block "rm -f marker abs"                "$(bash_in "rm -f $P/plans/.groundwork-active")"
check block "rm -rf plans"                    "$(bash_in 'rm -rf plans')"
check block "rm plans glob"                   "$(bash_in 'rm plans/.groundwork-*')"
check block "mv marker"                       "$(bash_in 'mv plans/.groundwork-active /tmp/')"
check block "overwrite marker by redirect"    "$(bash_in 'echo "test-plan: plans/old-test-plan.md" > plans/.groundwork-active')"
check block "Write marker"                    "$(write_in "$P/plans/.groundwork-active" "test-plan: plans/old-test-plan.md")"
check block "Edit marker"                     "$(edit_in "$P/plans/.groundwork-active")"
check block "git checkout plans"              "$(bash_in 'git checkout -- plans')"
check allow "cat marker"                      "$(bash_in 'cat plans/.groundwork-active')"

echo "== creating the marker (no marker yet) is allowed"
new_project creating
check allow "Write marker"                    "$(write_in "$P/plans/.groundwork-active" "plan: $PLAN_REL
test-plan: $TP_REL
")"
check allow "Bash writes marker"              "$(bash_in "printf 'plan: x\ntest-plan: y\n' > plans/.groundwork-active")"

echo "== after the user runs approve.sh"
new_project approved marker
if approve; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: approve.sh exited non-zero"; cat "$WORK/approve.err"; fi
if grep -qx 'Status: approved' "$P/$TP_REL" && [ "$(grep -c 'Status: approved' "$P/$TP_REL")" = 1 ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: approve.sh did not write exactly one Status line"; cat "$P/$TP_REL"; fi
if sed -n '2,4p' "$P/$TP_REL" | tr '\n' '|' | grep -q "^Plan: $PLAN_REL||Status: approved|$"; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: Status line not placed after the Plan line"; cat "$P/$TP_REL"; fi
if grep -q '^test-plan-sha256: [0-9a-f]\{64\}$' "$P/plans/.groundwork-approved" && grep -q '^plan-sha256: [0-9a-f]\{64\}$' "$P/plans/.groundwork-approved"; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: approval file lacks hashes"; cat "$P/plans/.groundwork-approved"; fi
check allow "Edit code"                       "$(edit_in "$P/src/app.js")"
check allow "Write code"                      "$(write_in "$P/src/new.js")"
check allow "Bash redirect into code"         "$(bash_in 'echo x > src/a.js')"
check allow "Bash sed -i code"                "$(bash_in "sed -i 's/a/b/' src/app.js")"
check allow "Bash python write"               "$(bash_in "python3 -c \"open('src/a.py','w').write('x')\"")"
check allow "run a script from plans/ after approval" "$(bash_in 'bash plans/fix.sh')"
check allow "Write verification file"         "$(write_in "$P/plans/2026-08-26-1430-add-retry-verification.md")"
check allow "rm marker at end of chain"       "$(bash_in 'rm plans/.groundwork-active')"
check allow "rewrite marker for a correction" "$(write_in "$P/plans/.groundwork-active" "plan: plans/b.md
test-plan: plans/b-test-plan.md
")"
check block "Edit approved test plan"         "$(edit_in "$P/$TP_REL")"
check block "Write approved plan"             "$(write_in "$P/$PLAN_REL")"
check block "Bash append to test plan"        "$(bash_in "echo x >> $TP_REL")"
check block "Bash sed -i plan"                "$(bash_in "sed -i 's/a/b/' $PLAN_REL")"
check block "Bash rm test plan"               "$(bash_in "rm $TP_REL")"
check block "Bash mv plan"                    "$(bash_in "mv $PLAN_REL /tmp/")"
check block "Bash rm -rf plans"               "$(bash_in 'rm -rf plans')"
check block "Bash approve again"              "$(bash_in "bash $CLAUDE_PLUGIN_ROOT/hooks/approve.sh $TP_REL")"
check block "Edit approval file"              "$(edit_in "$P/plans/.groundwork-approved")"

echo "== approval is void when an approved file changes another way"
new_project drift marker
approve
printf '\n### 1.2 sneaked in\n' >> "$P/$TP_REL"
check block "Edit code after test plan drift" "$(edit_in "$P/src/app.js")"
check_msg "drift message" "$(edit_in "$P/src/app.js")" "changed after the user approved it"
check allow "Edit test plan after drift (approval void)" "$(edit_in "$P/$TP_REL")"
new_project drift2 marker
approve
printf '\nextra\n' >> "$P/$PLAN_REL"
check block "Edit code after plan drift"      "$(edit_in "$P/src/app.js")"
check_msg "plan drift message names plan" "$(edit_in "$P/src/app.js")" "the plan $PLAN_REL"
approve
check allow "re-approve restores"             "$(edit_in "$P/src/app.js")"

echo "== approval of another test plan does not count"
new_project other marker
approve
printf 'plan: plans/b.md\ntest-plan: plans/b-test-plan.md\n' > "$P/plans/.groundwork-active"
printf '# Plan b\n' > "$P/plans/b.md"; printf '# Test Plan b\nPlan: plans/b.md\n' > "$P/plans/b-test-plan.md"
check block "Edit code under new chain"       "$(edit_in "$P/src/app.js")"
check allow "Edit new test plan"              "$(edit_in "$P/plans/b-test-plan.md")"
check allow "Edit old approved test plan (not active)" "$(edit_in "$P/$TP_REL")"

echo "== marker without a test-plan line"
new_project nopaths
printf 'plan: %s\n' "$PLAN_REL" > "$P/plans/.groundwork-active"
check block "Edit code"                       "$(edit_in "$P/src/app.js")"
check_msg "nopaths message" "$(edit_in "$P/src/app.js")" "does not name a test plan"

echo "== CLAUDE_PROJECT_DIR fallback when cwd is outside the project"
new_project projdir marker
out_json="$(input Edit "$(jq -nc --arg f "$P/src/app.js" '{file_path:$f, old_string:"a", new_string:"b"}')" "/")"
if printf '%s' "$out_json" | CLAUDE_PROJECT_DIR="$P" bash "$GUARD" 2>/dev/null; then FAIL=$((FAIL + 1)); echo "FAIL: CLAUDE_PROJECT_DIR fallback"; else PASS=$((PASS + 1)); fi

echo "== speed: large heredoc"
new_project speed marker
big="$(for i in $(seq 1 400); do echo "line $i of some plan text with > and | and ; in it"; done)"
start=$(date +%s)
check allow "big heredoc into plans/" "$(bash_in "cat > plans/big.md <<'EOF'
$big
EOF")"
end=$(date +%s)
if [ $((end - start)) -le 5 ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: large heredoc took $((end - start))s"; fi

echo "== the command log cannot be changed (before and after approval)"
for st in before after; do
  new_project "log$st" marker
  [ $st = after ] && approve
  mkdir -p "$P/plans/.groundwork-log"; printf '{}' > "$P/plans/.groundwork-log/20260826-143000-abc123.json"
  check block "$st: Write log entry"            "$(write_in "$P/plans/.groundwork-log/20260826-143000-abc123.json" '{"stdout":"ok"}')"
  check block "$st: Write new log entry"        "$(write_in "$P/plans/.groundwork-log/20260826-150000-ffffff.json" '{"stdout":"ok"}')"
  check block "$st: Edit log entry"             "$(edit_in "$P/plans/.groundwork-log/20260826-143000-abc123.json")"
  check block "$st: Bash redirect into log"     "$(bash_in 'echo "{}" > plans/.groundwork-log/20260826-150000-ffffff.json')"
  check block "$st: Bash sed -i log"            "$(bash_in "sed -i 's/fail/pass/' plans/.groundwork-log/20260826-143000-abc123.json")"
  check block "$st: Bash cp into log dir"       "$(bash_in 'cp /tmp/fake.json plans/.groundwork-log/')"
  check block "$st: Bash rm log entry"          "$(bash_in 'rm plans/.groundwork-log/20260826-143000-abc123.json')"
  check block "$st: Bash rm -rf log dir"        "$(bash_in 'rm -rf plans/.groundwork-log')"
  check block "$st: Bash rm log glob"           "$(bash_in 'rm plans/.groundwork-log/*')"
  check block "$st: Bash mv log dir"            "$(bash_in 'mv plans/.groundwork-log /tmp/')"
  check block "$st: Bash cd then rm"            "$(bash_in 'cd plans/.groundwork-log && rm -f *.json')"
  check block "$st: Bash rm -rf plans"          "$(bash_in 'rm -rf plans')"
  check block "$st: Bash python writes log"     "$(bash_in "python3 -c \"open('plans/.groundwork-log/x.json','w').write('{}')\"")"
  check block "$st: Bash git clean"             "$(bash_in 'git clean -fdx')"
  check allow "$st: Bash cat log entry"         "$(bash_in 'cat plans/.groundwork-log/20260826-143000-abc123.json')"
  check allow "$st: Bash grep the log"          "$(bash_in 'grep -rl "409" plans/.groundwork-log/')"
  check allow "$st: Bash jq the log"            "$(bash_in 'jq -r .stdout plans/.groundwork-log/20260826-143000-abc123.json')"
  check allow "$st: Bash git clean dry run"     "$(bash_in 'git clean -n')"
  check_msg "$st: log block message" "$(bash_in 'rm -rf plans/.groundwork-log')" "command log"
done
check allow "after: rm other file in plans/"    "$(bash_in 'rm plans/notes.md')"
check allow "after: mkdir plans/sub"            "$(bash_in 'mkdir -p plans/sub')"
new_project lognomarker
mkdir -p "$P/plans/.groundwork-log"
check allow "no marker: rm -rf log dir"         "$(bash_in 'rm -rf plans/.groundwork-log')"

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

echo
echo "passed: $PASS  failed: $FAIL"
[ $FAIL -eq 0 ]
