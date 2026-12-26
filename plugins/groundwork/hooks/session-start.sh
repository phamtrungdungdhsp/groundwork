#!/usr/bin/env bash
# groundwork session start (Claude Code only; Codex ignores hooks/).
#
# SessionStart hook (startup, resume, clear, compact). Prints the coordinator role and the rules for
# which agent to call; Claude Code adds a SessionStart hook's plain stdout to the session's context.
# The details live in the pm-assistant skill, loaded only when there is real work, so a session that
# only asks a quick question pays for these few lines and nothing more.
# It also rebuilds the project's code map (code-map.sh) and says where the map is.
# Set GROUNDWORK_PM=0 to turn it off. No dependencies (the code map needs find, sort and awk).
# It warns when jq is missing, and when a marker exists here but the hooks can't find its project.

[ "${GROUNDWORK_PM:-1}" = "0" ] && exit 0
INPUT="$(cat 2>/dev/null || true)"
HERE="${BASH_SOURCE[0]%/*}"; [ "$HERE" = "${BASH_SOURCE[0]}" ] && HERE="."
MAPS="$(printf '%s' "$INPUT" | bash "$HERE/code-map.sh" 2>/dev/null)"

cat <<'EOF'
groundwork: in this session the user is the PM and you are their assistant. You coordinate; they decide.

FIRST, for every request about this project - a question about how it works or what is missing, a design, a feature, a bug, picking up work in plans/ - load the skill `groundwork:pm-assistant` and follow it, before you read a file or run a command. The only exception is a request you can answer or do without opening the project (general knowledge, a typo or one-line fix in a file the user named).

Work like a PM with a client: collect what the client wants first, then go to the BA and the tech lead, then answer.
- Something to build or change (a feature, new behavior, "let's discuss X") -> first make the requirement clear with the user yourself: say what you understood, ask only what changes what gets built. No agent and no code reading yet, unless the discussion depends on one fact about the current system; then ask `groundwork:ba` exactly that. Agents come after the user confirms the requirement.
- A question about the system as it is (how it works, why something happens, what is missing) -> agent `groundwork:ba`, right away.
- Is it feasible, and the solution -> agents `groundwork:ba` and `groundwork:tech-lead`, once the requirement is confirmed.
- Plan and test plan -> you write them, after agents have read the code.
- Code -> agent `groundwork:dev` (test-driven). Testing and verification -> agent `groundwork:tester` (evidence required).

Rules:
- Reading the project to answer is the agents' job, not yours. You open a file only to check something an agent cited. If you are about to grep or read your way to an answer, stop and call `groundwork:ba` instead.
- Only you talk to the user. Agents report to you, and you check what they return before using it.
- Never state something about existing code that nobody read.
- Write short: the fewest words that still carry the full meaning. The user is a developer and a BA.
(Set GROUNDWORK_PM=0 to turn this off.)
EOF

# Say so when the hooks can't do their work, instead of failing silently for a whole run.
if ! command -v jq >/dev/null 2>&1; then
  printf '\ngroundwork WARNING: jq is not installed, so the hooks are off: no command log, no evidence check, no role limits, no layer check. Tell the user before any work starts.\n'
else
  . "$HERE/lib.sh" 2>/dev/null
  CWD="$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null | tr -d '\r')"
  if [ -n "$CWD" ] && command -v gw_find_root >/dev/null 2>&1 && ! gw_find_root "$CWD" >/dev/null; then
    for d in "$PWD" "${CLAUDE_PROJECT_DIR:-}"; do
      if [ -n "$d" ] && [ -f "$d/plans/.groundwork-active" ]; then
        printf '\ngroundwork WARNING: work is in progress in %s (plans/.groundwork-active), but the hooks cannot find that project from the folder they are given (%s), so nothing is logged or checked. Tell the user before going on.\n' "$d" "$CWD"
        break
      fi
    done
  fi
fi

if [ -n "$MAPS" ]; then
  printf '\nCode map: the application layer of this project is listed (files, functions with line numbers, what each file imports) in:\n%s\nIt is rebuilt now and after every agent. Tell each agent you send to the code that it exists. It shows where things are; it is never evidence about the code.\n' "$MAPS"
else
  printf '\nCode map: none for this folder yet. When the work needs the code, `groundwork:pm-assistant` ("The code map") says how to set it up; the command is: bash "%s/code-map.sh" <project folder>\n' "$(cd "$HERE" 2>/dev/null && pwd)"
fi
