---
name: writing-test-plan
description: "How to write the test plan file for a plan: a plain-English file saved next to the plan, one set of test cases per task, each a concrete numbered scenario ending in the expected result, plus how to run and observe the real system, the cases that come from the plan's decisions (duplicate delivery, dependency down, restart, lost response) and boundaries, and every existing test whose expected result changes. Used by pm-assistant after the user approves the task cards, and by course-correct. Trigger for 'write the tests for this plan', 'what should we test before coding this'. Do NOT use to write test code (assertions, framework syntax): that is the build step."
---

# Writing Test Plan

## What this is for

The test plan says what "correct" means, in words a person can read and agree with, before any code exists. The developer turns each case into one test; the tester carries each case out by hand on the real system. So a case earns its place only if someone could run it without seeing the code, and two people would run it the same way.

No test code here: no `expect(...)`, no mocks, no framework syntax.

When `pm-assistant` runs this, the user has already approved each case as one line on a task card. The test plan spells each line out into steps. It doesn't add or change an expected result; a case that turns out to be missing goes back to the coordinator.

## Before writing

Read the plan. Cases come from each task's Scenario (the happy path), Goal, Contract (one case per distinct response), Decisions and Rules, and Workflow, plus the plan's Impact section. If a task plainly involves a mechanism choice but the plan has no Decision for it, don't invent one to test against: the plan is fixed first.

## Structure

```markdown
# Test Plan: <Plan title>
Plan: plans/<same-timestamp>-<same-slug>.md

## How to run and observe

**Environment:** <local or staging, and how to start or reach it>

**Accounts and data:** <which test accounts and seed data to use>

**Where to see results:** <responses, a stubbed inbox, logs, a read-only view of the database or queue>

**Waiting and time:** <how a time-based case is triggered without really waiting>

**Real or stand-in:** <which services the cases touch, and whether each runs for real>

## Task 1: <task name, matching the plan>

### 1.1 <short title>
<one line: what this case checks>

**Type:** happy path

**Workflow:**
1. <setup or action, in plain English>
2. <next action>
3. Result: <the expected outcome>

### Existing tests that change

#### 1.C1 <existing test's name>
**Test:** <file path> - "<test name as it appears in the code>"

**Why:** <which rule or goal of the task changes this behavior>

**Old workflow:**
1. <what the test does today>
2. Result: <what it expects today>

**New workflow:**
1. <the same steps where nothing changes>
2. Result: <what it must expect after the change>
```

Put a blank line between every field and around every list and table. Number cases `<task>.<n>`. `Result:` is always the last line of the Workflow, never a separate field. Types: happy path, edge case, error case, concurrency, security.

## How to run and observe

The tester has to run the real system and see what happened without asking anyone. Find these in the project (README, scripts, config) and ask only for what you can't find:

- **Environment:** local or staging, with the command or address. Never production.
- **Accounts and data:** what exists, and what needs creating.
- **Where to see results:** how to read what the system did. Email, SMS and payments go to a stub or test mode; say where to look.
- **Real or stand-in:** every service the cases go through (your own, other teams', the vault, the queue) and how each runs for real. A case that only passes against a stand-in can only be marked not verified, so a service that can't run for real is named here, before any code.
- **Waiting and time:** a configurable delay, a test clock, or seed data with past timestamps. Something that doesn't change the code under test.

A project with nothing to run (a library) says how it is exercised instead.

## Choosing cases

For each task: the happy path, one case per distinct response in its Contract, and the edge and error cases its Goal or Workflow implies. Every case traces back to something in the plan; don't pad.

**From the Decisions.** A chosen mechanism has behavior the user can observe:

- **Async or queued work:** the caller gets its response before the work finishes; the work does complete; a failed job is retried; the same job delivered twice has one effect; pending work survives a restart.
- **Calling another service:** what the caller sees when it is slow, times out or is down, and that nothing is left half done.
- **Lost response:** the other service does the work, the response never arrives. Afterwards both sides agree, and the work was done once. Every call that changes something in another service gets this case.
- **Data loss:** the process restarts, or the consumer fails, in the middle; nothing the plan promised to keep is gone.
- **Where state lives:** still there after a restart, or visible from a second instance, when the plan relies on that.

Test these through what the system shows (responses, stored records, logs), not the mechanism's internals. "The retry happens after the delay, and only once" still holds if the mechanism changes; "`queue.add` was called" doesn't. These cases also catch a mechanism quietly swapped for another: a timer fails "pending work survives a restart".

**From boundaries.** Only when the plan's Impact or a task's Rules name one:

- **A copy:** for each event that changes the original, the copy follows (or the change is refused).
- **State guarded against races:** another writer, an existing path named in the plan, changes it at the same time and the result is still correct. Type: concurrency.
- **An effect outside the database** with database writes: a later step fails, and the earlier external effect never happened.
- **Shared storage:** two owners with look-alike data; acting as one leaves the other's untouched. Type: security.
- **Outside limits:** the longest real input still fits the limit written in the plan.
- **IDs from outside:** the same ID in another form (uppercase, extra spaces) reaches the same record; a malformed one is refused before anything is looked up.
- **Batches:** one bad item is refused, the others succeed, each with its own result.
- **Existing data:** data stored before the change can still be reached afterwards.
- **A core flow across services:** at least one case runs it end to end.

## Existing tests that change

When a task changes existing logic, some existing tests stop being right. Changed silently, a test gets bent to fit the code and nobody sees that an expected result moved. So before any code:

- **Find them.** Search the tests for the function, endpoint, rule or message the task changes, and the plan's Impact rows. A test whose steps and result stay valid isn't listed.
- **One entry per test,** numbered `<task>.C<n>`, with the old and the new workflow in full, steps that don't change kept identical so the difference shows.
- **A test to delete** gets an entry too: its old workflow, `**New workflow:** removed`, and why.

No test changes: leave the heading out. Couldn't search: say so in the task.

## Keeping it short

Merge cases that are one scenario seen from several angles.

**Variation table:** same setup and action, different input and result.

```markdown
### 2.3 Rejects invalid payment amounts
**Type:** error case

**Covers:** Contract, 400 responses

**Workflow:**
1. Open a payment that is eligible for retry.
2. Submit the retry using each amount below.
3. Result: each is rejected with the stated response, and nothing is scheduled.

| Amount | Expected response |
|--------|-------------------|
| zero | 400, "amount must be positive" |
| missing | 400, "amount required" |
```

**Several effects of one action** (the response, the stored record, an email): one case whose `Result:` lists each.

Cases stay separate when they differ in what must be set up or in which response the Contract promises, and always for security and concurrency. Every row needs its own specific expected result, and a merged case says what it `**Covers:**`. A row is "2.3, row 2".

## Writing a Workflow

Discrete numbered steps, in the order they happen, ending in an observable result. Specific enough that two people do the same thing; literal sample data only when the value itself is what's tested.

> 1. Set up a payment that already has a retry scheduled.
> 2. Trigger another retry on that payment.
> 3. Result: the second attempt is rejected, and the original retry is left untouched.

Not a summary ("given a payment with a retry, another retry is rejected"), not code (`assert response.status_code == 409`), not vague ("the retry logic works correctly").

## Saving

Same timestamp and slug as the plan: `plans/<YYYY-MM-DD-HHmm>-<slug>-test-plan.md`.

## After saving

When `pm-assistant` or `course-correct` runs this, go on as that skill says. When the user asked for a test plan directly, tell them where it is with a short recap (cases per task) and stop until they have reviewed it.
