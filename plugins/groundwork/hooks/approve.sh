#!/usr/bin/env bash
# Approve a groundwork test plan. Meant to be run by the USER, never by the agent.
#
#   bash <plugin>/hooks/approve.sh plans/<timestamp>-<slug>-test-plan.md
#
# In Claude Code, type it in the prompt with the ! prefix (the groundwork hook prints the exact command),
# or run it in any terminal from the project folder.
#
# It writes a "Status: approved" line into the test plan, then records the sha256 of the test plan and of
# its plan in plans/.groundwork-approved. While plans/.groundwork-active names this test plan, the
# groundwork hook then allows code changes and freezes both files. Any later change to either file
# voids the approval.

set -e
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

die() { printf 'groundwork approve: %s\n' "$1" >&2; exit 1; }

[ $# -eq 1 ] || die "usage: approve.sh <path to the test plan, e.g. plans/2026-08-26-1430-add-payment-retry-test-plan.md>"
TP="$(gw_resolve "$1" "$PWD")"
[ -f "$TP" ] || die "no such file: $TP"
PLANS_DIR="$(dirname "$TP")"
[ "$(basename "$PLANS_DIR")" = "plans" ] || die "the test plan must be inside a plans/ folder: $TP"
ROOT="$(dirname "$PLANS_DIR")"
MARKER="$PLANS_DIR/$GW_MARKER_NAME"
APPROVED="$PLANS_DIR/$GW_APPROVED_NAME"

# The plan this test plan belongs to: from the marker when it names this test plan, else the test plan's "Plan:" line.
PLAN=""
M_TP="$(gw_field "$MARKER" test-plan)"
if [ -n "$M_TP" ] && [ "$(gw_resolve "$M_TP" "$ROOT")" = "$TP" ]; then
  M_PLAN="$(gw_field "$MARKER" plan)"
  [ -n "$M_PLAN" ] && PLAN="$(gw_resolve "$M_PLAN" "$ROOT")"
elif [ -f "$MARKER" ]; then
  printf 'groundwork approve: warning: plans/%s names a different test plan (%s); approving this one anyway, but the hook keeps blocking until the marker and the approval name the same test plan.\n' "$GW_MARKER_NAME" "${M_TP:-none}" >&2
fi
if [ -z "$PLAN" ]; then
  P_LINE="$(gw_field "$TP" Plan)"
  [ -n "$P_LINE" ] && PLAN="$(gw_resolve "$P_LINE" "$ROOT")"
fi
[ -n "$PLAN" ] || die "cannot tell which plan this test plan belongs to: add a 'Plan: plans/<...>.md' line to it"
[ -f "$PLAN" ] || die "the plan does not exist: $PLAN"

# Write "Status: approved": replace an existing Status line, else add it after the Plan: line (or the title).
TMP="$(mktemp "$PLANS_DIR/.gw-approve.XXXXXX")"
awk '
  { lines[NR] = $0 }
  END {
    st = 0; pl = 0
    for (i = 1; i <= NR; i++) {
      l = tolower(lines[i]); sub(/\r$/, "", l)
      if (!st && l ~ /^[*_ ]*status[*_ ]*:/) st = i
      if (!pl && l ~ /^plan:/) pl = i
    }
    at = pl ? pl : 1
    for (i = 1; i <= NR; i++) {
      if (i == st) { print "Status: approved"; continue }
      print lines[i]
      if (!st && i == at) { print ""; print "Status: approved" }
    }
  }
' "$TP" > "$TMP"
cat "$TMP" > "$TP"
rm -f "$TMP"

TP_SHA="$(gw_sha256 "$TP")"
PLAN_SHA="$(gw_sha256 "$PLAN")"
[ -n "$TP_SHA" ] && [ -n "$PLAN_SHA" ] || die "no sha256 tool found (need sha256sum, shasum or openssl)"

{
  printf '# Written by groundwork hooks/approve.sh when the user approved the test plan. Do not edit.\n'
  printf 'test-plan: %s\n' "${TP#"$ROOT"/}"
  printf 'test-plan-sha256: %s\n' "$TP_SHA"
  printf 'plan: %s\n' "${PLAN#"$ROOT"/}"
  printf 'plan-sha256: %s\n' "$PLAN_SHA"
  printf 'approved-at: %s\n' "$(date '+%Y-%m-%d %H:%M:%S %z')"
} > "$APPROVED"

printf 'Approved %s\n  plan: %s\nBoth files are now frozen for the agent. Any change to either one voids the approval.\n' "${TP#"$ROOT"/}" "${PLAN#"$ROOT"/}"
