---
name: verify-change
description: "The verification step, run once when every task of a plan is built, by a fresh agent that didn't write the code and gets only the plan, the test plan and the verification file path (never the diff or the developer's reasoning). Runs the real system through its real interface, carries out every test-plan case, task by task, and saves evidence for each (what was done, what was observed, the command log entry that shows it, pass / fail / not verified) to a verification file next to the plan. Used by the tester agent. Reports failures back; never edits code, the test plan or an expected result. Never run against production."
---

# Verify Change

## What this is for

The tests were written by whoever wrote the code, so they share its blind spots: green tests, and a route that isn't wired, a job that never runs, a response that differs from the Contract. This is a second, independent look. It doesn't re-run the test suite; it uses the system the way the test plan describes, through the real interface, and keeps evidence.

The user then reviews a short list of proven results instead of a diff.

## Who runs it, and with what

A fresh agent that didn't write the code (a subagent, or a fresh session where the tool has none), given three things only:

- the path of the plan
- the path of the test plan
- the path of the verification file

Not the diff, not the developer's reasoning, not a summary of what was built: those carry the view this check must be free of. If you are that agent, don't go looking for them (no reading the diff or the commit log of the work).

It runs once, when every task is built: the system is started and set up once and every task's cases run against it, in the plan's order. You report to the coordinator (the agent that started you, or the user when you run this directly) and you fix nothing. After a fix, a new fresh agent verifies: the cases of the tasks that failed or that the fix touched or could reach; other passing tasks keep their results.

## Step 1 - A safe target, and how to run it

- **Never production.** Local or staging only. If the target looks like production, or you can't tell, stop and report.
- **Effects that leave the system** (email, SMS, payments, third-party APIs) are stubbed or in test mode before you trigger them.
- **How to run it** is the test plan's "How to run and observe": how to start or reach the system, accounts and data, where to see results, how to trigger time-based cases. Use the accounts it names and create what is missing only through the system's normal paths. If the section is missing or doesn't work, stop and report it as blocked; don't invent your own way.
- **Real dependencies.** Every service the cases go through runs for real, as "Real or stand-in" says. A stand-in answers what it was set up to answer and shows nothing about the real system. Effects that reach real people or money are the exception and stay stubbed; record that.

## Step 2 - Keep the check independent

- **Work from the test plan, not the code.** Don't read the implementation to decide what to do or what correct looks like.
- **Use the real interface** (UI, public API, CLI) with a real caller's credentials. No internal functions, no direct database writes, no admin access to get past a problem. Being blocked is the result.
- **Check state read-only.** A "success" response means little if no record exists, or two do: read the database, logs or queue.
- **Change nothing to make a case pass:** not the code, not the test plan, not the expected result. The means the test plan names for shortening time are part of the case, not a change.

## Step 3 - Run each case, task by task

Start the system once; restart only when a case needs it. For each task, go through its IDs one at a time, including the cases that come from the plan's Approach (duplicate delivery, dependency down, restart, lost response). A case with a variation table: every row.

**Existing tests that change** (`2.C1`, ...): carry out the New workflow and check its `Result:`; then the Old workflow, and confirm the old result no longer happens. A system that still does the old one, or both, fails the entry. For an entry marked removed, confirm the old behavior is gone. Also check that the test in the code now matches the New workflow (the one place you read test code).

**A test plan from `course-correct`:** skip the IDs under `Removed or replaced`; after the correction's own cases, re-check the original IDs under `Still must hold`, using the original test plan for their steps.

For each case record: the steps you did, in short; what it ran against (which services were real, which were stand-ins); what you observed, as an exact excerpt (status and body, a log line, a stored row); the evidence; and the result: **pass** (matches the case's `Result:`), **fail**, or **not verified** (couldn't be run, with the reason).

**Evidence.** Some tools record every command and its output and report an entry id after each (in Claude Code, groundwork's hooks do, in `plans/.groundwork-log/`, while the work is active). Where that log exists, each case cites the entry whose output shows the result: `log: <id>` followed by a short excerpt copied exactly from that output, in backticks. **A pass without that evidence is not a pass:** mark it not verified and say why. A result visible only where no command records it (a browser page) is backed by a command that shows the same thing (an API call, a read-only query), or marked not verified. Never write to the log.

Keep the cost in proportion:

- **High stakes** (money, permissions, data writes, concurrency, anything the plan flagged): every case.
- **Low stakes** (display text, a simple read): the happy path and one error case.
- The cheapest channel that shows the result: HTTP calls or the CLI before a browser, which is for cases about what the UI shows.
- Short evidence: the relevant lines, not whole logs.
- Use a project script that already drives these checks. Don't add one silently; suggest it in your report.

## Step 4 - What each outcome means

- **Every case passes:** write the file and report.
- **A case fails:** finish the other cases, then report every failure together, each with its ID, the expected and the observed result.
- **Reasonable behavior that differs from the test plan:** the test plan may be wrong. Record what you saw as a fail, say so in the report, and leave the test plan alone. The coordinator decides.
- **Behavior that doesn't match the plan's Approach** (a timer where the plan says a queue): a fail, even when the visible result looks right.
- **A case that can't be run:** not verified, with the reason. Never pass.
- **An outcome decided by a stand-in:** not verified; name the stand-in and what is needed to run it for real. Never pass.

## Step 5 - Write the verification file

Same date-time and slug as the plan:

```
plans/<YYYY-MM-DD-HHmm>-<slug>-verification.md
```

One section per task. When a task is verified again after a fix, replace its section and note the earlier failure briefly.

```markdown
# Verification: <Plan title>
Plan: plans/<same-timestamp>-<same-slug>.md

Test plan: plans/<same-timestamp>-<same-slug>-test-plan.md

Environment: <where this ran, and the commit if known>

## Task 1: <task name>

**Summary:** <passed / failed / partly verified, in one sentence>

| ID | Result |
|----|--------|
| 1.1 | pass |
| 1.2 | fail |
| 1.3 | not verified |

### 1.1 <case title>

**Steps:** <what was done, in short>

**Ran against:** <the real services; any stub or stand-in, named>

**Observed:** <exact excerpt>

**Evidence:** log: <entry id> `<short excerpt copied exactly from that entry's output>`

**Result:** pass

### 1.2 <case title>

**Steps:** ...

**Observed:** ...

**Expected:** <the test plan's Result, only for failures>

**Result:** fail

## Not verified
- <ID, and why it couldn't be run, or which stand-in decided its outcome>

## Left behind
- Test accounts, records, or other data this check created.
```

Put a blank line between every field and around every list and table. Leave out sections with nothing in them. Don't delete what is under `Left behind` unless asked.

## At the end

Report where the verification file is, how many cases passed, and each fail or not-verified item with its reason. Then stop. Fixing is the developer's work, and whether the work is accepted is the user's decision.
