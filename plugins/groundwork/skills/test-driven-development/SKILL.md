---
name: test-driven-development
description: "The build step: implements the tasks of an approved plan and test plan, test first. Writes one test per test-plan case, traceable by ID, confirms it fails for the right reason, then implements just enough to pass, in the right architectural layer, following the plan's decisions and checking for the bugs that only show under real traffic (races, half-done writes, duplicate calls, lost responses and data loss). Used by the dev agent, or directly once a test plan exists ('let's implement this', 'write the code for this plan'). Do NOT use to decide what to build (writing-plans) or what to test (writing-test-plan)."
---

# Test-Driven Development

## What this is for

Here the plan and the test plan become code. Two things go quietly wrong at this point: a test drifts from what the test plan said, and business logic ends up in infrastructure code or the other way round. Both are cheap to prevent now and expensive later.

## Before starting

You need the approved plan and test plan. Work one task at a time, in the plan's order. Rows in the plan's Impact section that point at the current task are part of it, even when the code is in another module or repo.

**Who you answer to.** The coordinator: the agent that gave you the work, or the user when you run this directly. Where this skill says stop and report, that is who decides. You don't edit the plan or the test plan.

## Step 1 - Find the project's architecture

Find out how this project is organized before placing code: existing directories that separate business logic from technical concerns, an `ARCHITECTURE.md` or README that documents it, a project-specific rule. For backend code, load `backend-clean-architecture` and the reference for the project's stack, and place code by its rules and the task's Placement.

When sources disagree: the project's own rules (its `ARCHITECTURE.md`, its layer check) win over `backend-clean-architecture`, which wins over the general heuristic in Step 2. Say so when you follow the project over the skill.

**The layer check.** If the project has one (`scripts/check-layers.sh`, usually with `.groundwork/layers`), run it when a task's tests are green. A task whose layer check fails is not done, even with every test green: move the code, don't edit the check, its config or its vendor list.

A new project with no convention: propose one and report it before creating top-level structure.

## Step 2 - Business logic or infrastructure

Ask of each piece: **would it change because a business rule changed, or because a technology changed?**

- A change in requirements (how many retries, what counts as a valid discount, the order of steps) changes it: business logic, in the application layer.
- A change in tooling (Postgres to DynamoDB, one payment provider to another, REST to gRPC) changes it: infrastructure.

Code that imports a driver, SDK, ORM or client is infrastructure. Business logic uses the project's own plain types and says what it needs ("something that can look up a payment by ID"), not how. Infrastructure depends on interfaces the business layer defines, never the reverse.

Deciding whether a payment may be retried is business logic. Calling the provider to charge the card, and the query that reads the retry count, are infrastructure.

## Step 3 - Write the tests from the test plan

One test per test-plan case, carrying its ID in the name (`test_1_1_reject_duplicate_retry`) or in a comment above it. The steps become arrange and act; the `Result:` line becomes the assertion, with several assertions when the result names several outcomes.

Don't reinterpret a case while writing it. If it looks wrong or incomplete against the real code, stop and report. When a task's tests are written, cross-check: every ID has exactly one test, and no test lacks an ID. An extra test you think is needed is reported, not added silently.

**Fakes.** A fake kinder than the real thing hides the bugs these tests exist to catch. When a test replaces a dependency on the path it tests:

- It behaves like the real thing: returns nothing where the real one has nothing, refuses what the real one refuses, and derives keys and signatures with the same code the real path uses.
- Reuse the project's existing fake, and fix it if it is wrong, before writing a looser one.
- A fake can't prove a core flow. Note in the test which fake it relies on; the verification runs the flow against the real services.

**Existing tests that change.** A task's `Existing tests that change` entries (`2.C1`, ...) are the only existing tests you may change. Make each do what its New workflow says, put the entry ID in a comment above it, delete the ones marked removed. If another existing test needs changing, stop and report: its entry goes into the test plan before the test changes.

When the test plan comes from `course-correct`, delete or replace the tests for IDs under `Removed or replaced`; tests for IDs under `Still must hold` stay as they are and stay green.

## Step 4 - Confirm red

Run the new tests before any implementation. Each fails, and why matters:

- The behavior doesn't exist yet (the assertion fails, or the code isn't there): a correct red.
- A typo, an import error, a broken setup, an error thrown before the assertion the `Result:` describes: not a red. Fix the test.
- A changed existing test fails too, because the code still does the old workflow. If it passes, it isn't checking what changed.
- A test that passes with no implementation: stop. Either the behavior already exists (report it) or the test doesn't exercise what it claims.

## Step 5 - Implement, minimally, in the right place

Write just enough to turn the red tests green, each piece placed by Steps 1 and 2.

**Follow the plan's Approach** (the task's Decisions and Rules) as written: sync or async, the protocol, the queue, what to reuse. Don't swap in another mechanism because nearby code does, or because it is quicker. If it can't work against the real code, stop and report what you found.

### Bugs to check for while implementing

None of these show in a quick manual test. Apply them in proportion to what is at stake; when the safer option has a real cost (latency, complexity) and the plan doesn't settle it, report it.

**Lost response and data loss.** Service A calls service B; B does the work; the response never reaches A (network drop, timeout, A restarts). A thinks it failed, B thinks it is done, and a blind retry does it twice. For every call that changes something in another service: send an idempotency key so a retry is safe, record "pending" on your side before the call, and settle what stays pending by looking up B's status or with a reconcile job. The same family: acknowledge a queue message only after its work is done; don't keep work that must survive only in memory; never drop or overwrite data without a way back. If the plan doesn't say how a case like this is handled, report it with the situation and a proposed handling; don't ship the gap silently.

**Race conditions.** If two of these ran at the same instant, what is the correct outcome? Last-write-wins is fine for a "last seen" timestamp and a bug for an inventory count or a withdrawal. Those need a mechanism: an atomic update, a version check, or a row lock. A mechanism only protects the writers that use it: find every place that writes the same state, including existing code elsewhere, and put all of them under the same lock, taken in the same order. Read the data you are about to change after taking the lock.

**Atomicity.** Several writes as one action go in one transaction when a partial result would be broken. Writes across systems that can't share a transaction (your database and a third-party API) need what the plan decided (retry, reconcile job, outbox); if it didn't decide, report it. The opposite mistake: an effect that can't be undone (an email, a vault delete, a call to another service) inside a transaction. Run it only after the outermost commit, and check where that really is: your function may itself be called inside a transaction.

**Consistency.** Invariants (a balance never negative, a total equal to its parts) are enforced at a real boundary: a check before the write, a database constraint, a transaction. Not by trusting every code path. Eventual consistency is fine when it is chosen, and said.

**Idempotency.** Anything that can be triggered twice for one effect (a retried request, a redelivered webhook, a double click) behaves as the Contract says on the second call. If the Contract is silent and a second call is plausible, report it.

**Timeouts.** Every call to something you don't control (another service, the database, a queue) has one.

**N+1 queries.** No query or API call per item inside a loop over data that grows; batch it.

**Unbounded queries.** A result that grows with user data is paginated or capped.

**Messy input.** IDs and names from outside are normalized once, where they enter, and validated before a query or key is built from them. In a batch, refuse the bad item and carry on, unless the plan says all or nothing.

**Authorization on the resource.** Logged in is not allowed: whenever a caller passes an identifier, check that this caller may touch that specific record.

## Step 6 - Confirm green

Run the tests. The task's tests pass. A test outside the task that now fails is a regression: look into it, and don't change its expected result. If the new behavior really makes it wrong, it needs an `Existing tests that change` entry, so report it.

If the task's own tests still fail, read the failure and diagnose before changing anything. At most two or three diagnosed attempts; then stop and report what fails and what you ruled out.

## Step 7 - Refactor

With the tests green, clean up names, duplication and structure, re-running the tests after each small change. A refactor never touches the tests. If one turns a test red, revert it at once and retry only when you know why.

## Between tasks, and at the end

When a task is green and refactored, go straight to the next. The tests are the check between tasks.

When every task you were given is green, report: tasks done, test-plan IDs covered, the test command and its result, the layer check result, and anything noticed and left alone. The verification is not yours to do: it runs once for the whole plan in a fresh agent that didn't write the code (`verify-change`), given only the plan, the test plan and the verification file path. When you run this skill directly, with no coordinator, start that fresh agent (or a fresh session) yourself. Failures it reports come back to you to fix, with the same two or three diagnosed attempts, and a new fresh agent verifies again.

Stop and report when:

- a test or a verification failure is still red after the allowed attempts
- the test plan looks wrong, a case is missing, or its "How to run and observe" doesn't work
- the Approach can't be followed, or a decision the plan flagged is still open
- a tool call was blocked (don't look for another way)

## Before calling it ready for a pull request

When the plan is verified, check that the work installs and builds from a clean checkout (a fresh worktree or clone of the branch, in every repo the work touched): no dependency pointing at a local path or tarball, no unpublished version, no generated file the build needs but isn't committed. In that clean checkout the layer check must pass too, when the project has one. Report anything that fails; the work isn't ready for a pull request until this passes.

When you run this skill directly, finish by pointing the user to the verification file, naming any core flow that could only be marked not verified, and deleting `plans/.groundwork-active`. Under a coordinator, the coordinator does that.
