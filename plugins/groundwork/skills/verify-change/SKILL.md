---
name: verify-change
description: Use this once test-driven-development has finished every task in the plan (all tests green, refactor done). Runs once, at the end of the plan, in a fresh, independent agent that gets only the plan, the test plan and the verification file path (never the diff or the implementer's reasoning), and checks the finished work by running the real system through its real interface and carrying out each test-plan case, task by task, step by step, then saves evidence for every case (what was done, what was observed, the command log entry that shows it where the tool keeps one, pass / fail / not verified) to a verification file next to the plan. Confirms the work does what the plan promised, instead of trusting the tests the implementer wrote. Reports and hands failures back, never edits the test plan or expected results to make a case pass. Never run against production.
---

# Verify Change

## What this is for

The tests written during `test-driven-development` were written by the same agent that wrote the code, so they share its blind spots. They can be green while the real system does something else: a route that isn't wired up, a queue job that never runs, a response that differs from the Contract. This step is a second, independent look. It doesn't re-run the test suite. It uses the system the way the test plan describes, through the real interface, and keeps evidence of what it saw.

The point is that the user can review a short list of proven results instead of reading the code diff.

## Before starting

You need the plan and the approved test plan for this work (`plans/`), and every task in the plan gone green in `test-driven-development`. Verification runs once, at the end of the plan, over all the tasks: the system is started and set up once (images built, services up, data seeded) and every task's cases run against it, instead of rebuilding the environment after each task. Go through the tasks in the plan's order.

## Runs in its own agent

This check always runs in a fresh agent that didn't write the code: a separate agent (subagent) where the tool has one, otherwise a fresh session. The agent that implemented the plan starts it and gives it only three things:

- the path of the plan
- the path of the test plan (its "How to run and observe" section included)
- the path of the verification file

Nothing else: not the diff, not the implementer's reasoning, not a summary of what was built or how. Those carry the implementer's view of the work, which is exactly what this check is meant to be free of. If you are the verifying agent, don't go looking for them either (no reading the diff or the commit log of the work).

The verifying agent writes its results to the verification file and reports back in a few lines: which IDs passed, failed or are not verified, and why for each one that didn't pass. It doesn't fix anything. After a fix, a new fresh agent verifies again, never the one that verified it before and never the implementer. It re-runs the cases of the tasks that failed or were touched by the fix, and the cases of other tasks that the fix could reach; passing tasks the fix didn't touch keep their results.

## Step 1 — Confirm the target is safe, and how to run it

- **Never production.** Only run against a local or staging system. If the target looks like production, or you can't tell, stop and ask.
- **Effects that leave the system:** emails, SMS, payments, third-party APIs. Confirm they're stubbed or in test mode before triggering them.
- **How to run it:** the test plan's "How to run and observe" section says how to start or reach the system, which accounts and data to use, where to see results, and how to trigger time-based cases. Use it. If a project script already drives these checks, use that too.
- **If that section is missing, or doesn't work when you try it:** stop and report it as blocked. Don't guess, and don't invent your own way to run or observe the system. The user can fix the test plan and the loop continues.
- **Accounts and data:** use the ones it names. Only create what's missing through the system's normal paths.
- **Real dependencies:** check that every service the task's cases go through is running for real, as the test plan's "Real or stand-in" says: your own services, other teams' services, the vault, the policy service, the queue. A mock or stand-in for one of them answers whatever it was set up to answer, so a case that goes through it shows nothing about the real system. Effects that reach real people or real money (email, SMS, payments) are the exception: those stay stubbed or in test mode, and you record that.

## Step 2 — Keep the check independent

- **Work from the test plan, not the code.** The steps come from each case's Workflow in the test plan. Don't read the implementation to decide what to do or what "correct" looks like.
- **Use the real interface** (UI, public API, CLI) with the credentials a real caller would have. Don't call internal functions, write to the database directly, or use admin access to get past a problem. If something blocks the case, that is the result.
- **Read-only checks of state.** To confirm what the system stored or did, read the database, logs, or queue through read-only access if you have it. A "success" response means little if no record exists, or two do.
- **Don't change anything to make a case pass.** Not the code, not the test plan, not the expected result. If a case fails, that's a result to record. Using the means the test plan names for shortening time (a config value, a test clock, seed data) is part of running the case, not a change.

## Step 3 — Run each case, task by task

Start the system once and keep it running for the whole check; rebuild or restart only when a case needs it (a restart case, a config value the test plan names). Then, for each task in the plan's order, go through its test-plan IDs one at a time, including the cases that come from the plan's Approach (duplicate delivery, dependency down, restart). For a case with a variation table, check every row.

When the task has `Existing tests that change` entries (`2.C1`, ...), verify each one like a case: carry out its New workflow through the real interface and check its `Result:`. Then carry out its Old workflow and confirm the old result no longer happens; a system that still does both, or still does the old one, fails the entry. For an entry marked removed, confirm the old behavior is gone. Also check that the test in the code now matches the New workflow (it's the one place you read test code), and fail the entry if it was changed to something else.

When the test plan comes from `course-correct`, skip the IDs under `Removed or replaced`. After the correction's own cases, re-check the original IDs under `Still must hold` the same way, using the original test plan for their steps, and record them in the same file.

For each case, record:

- the steps you actually did, in short
- what it ran against: which services were real, and which (if any) were stubs or stand-ins
- what you observed, as an exact excerpt (status and body, a log line, a stored row), not a paraphrase
- the evidence, where the tool keeps a command log (see below)
- the result: **pass** (matches the case's `Result:`), **fail** (doesn't), or **not verified** (couldn't be run, with the reason)

**Command log as evidence.** Some tools record every command you run and its output, and tell you an entry id after each one (in Claude Code, groundwork's hooks do this while the chain runs, in `plans/.groundwork-log/`). Where that log exists, each case cites the entry whose output shows the result, as `log: <id>` followed by a short excerpt copied exactly from that output in backticks. A pass without that evidence is not a pass: mark the case not verified and say why. When the result is only visible somewhere a command doesn't record (a browser page), back it with a command that shows the same result, such as an API call or a read-only query, or mark it not verified. Never write to the log. Where the tool keeps no command log, record the observed excerpt as before.

Keep the cost proportional to what's at stake:

- **High stakes** (money, permissions, data writes, concurrency, anything the plan flagged): verify every case.
- **Low stakes** (display text, a simple read): the happy path and one error case are enough.
- Choose the cheapest channel that can show the result. For a backend, HTTP calls or the CLI with text evidence are cheaper and clearer than driving a browser. Use a browser only when the case is about what the UI shows.
- Keep evidence short: the relevant lines, not whole logs.
- If the project has a script that already drives these checks, use it. If you'd be re-creating the same driver for every case and none exists, suggest adding one to the project and ask first. Don't add it silently.

## Step 4 — Decide what happens next

- **Every case passes:** write the report and report back.
- **A case fails and the code is at fault:** finish the other cases, then report every failure back together. `test-driven-development` fixes them, and a new fresh agent verifies again. Stay within the same limit TDD uses: at most 2-3 diagnosed attempts, then stop and report what's failing and what you've ruled out.
- **The system's behavior looks reasonable but differs from the test plan:** the test plan may be wrong. Stop and ask the user. Do not edit the test plan or its expected results yourself. If the user agrees, `course-correct` is the way to change it.
- **Behavior that doesn't match the plan's Approach** (a timer where the plan says a queue): that is a failure, even if the visible result looks right.
- **A case can't be run:** mark it **not verified** and say why. Never mark it pass.
- **A case's outcome came from a stand-in** (a fake service decided whether the request was allowed, or what data came back): mark it **not verified**, name the stand-in, and say what's needed to run it for real. Never mark it pass, even when everything else matches.

## Step 5 — Write the verification file

Use the same date-time and slug as the plan. Save to:

```
plans/<YYYY-MM-DD-HHmm>-<slug>-verification.md
```

Write one section per task. If a task is verified again after a fix, replace its section and note the earlier failure briefly.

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

**Evidence:** log: <entry id> `<short excerpt copied exactly from that entry's output>` (where the tool keeps a command log)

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

Put a blank line between every field and before and after every list or table, so they render apart. Leave out sections with nothing in them. Don't delete the data under `Left behind` unless the user asks.

## At the end

When every task is verified, tell the user where the verification file is and give a short recap: how many cases passed, and any fail or not-verified items. Then stop. Whether the work is accepted is the user's decision.
