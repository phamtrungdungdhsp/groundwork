---
name: writing-plans
description: "How to write the plan file for a piece of coding work: a short, plain-English file saved to plans/ with an overview that tells the story, goals, database changes mapped to the tasks that need them, an impact list of everything outside the new code that the change reaches, and tasks that each have a scenario, a goal, placement, a contract, the decisions and rules (the mechanisms chosen, such as sync vs async, queue vs timer, database vs cache, and how failures like a lost response are handled) and a workflow. Used by pm-assistant after the user approves the task cards, and by course-correct. Trigger for 'write a plan for X', 'break this into tasks'. Do NOT use for a single, obvious, one-step change."
---

# Writing Plans

## What this is for

A plan fixes *what* gets built, in *what order*, by *which mechanisms*, before any code exists. It is not code: function bodies, library calls and snippets belong to the build. The mechanism (sync or async, queue or timer, database or cache) does belong here, because a wrong one is expensive to undo and invisible in a diff.

The plan is read by people and agents who were not in the conversation. Write it so they can't misread it: plain English, one concrete example carried through, every term explained.

When `pm-assistant` runs this, the user has already approved the task cards. The plan spells those cards out. It adds detail; it never adds a task, a mechanism, a schema change or an expected result that wasn't approved. If writing it shows one is needed, that goes back to the user first.

## Before writing

The problem is understood and the code has been read. Every statement about how the system works today comes from a file someone opened, not from memory; what nobody could check is marked `[not checked]`, and a meaning you inferred is marked `[confirm]`.

## Structure

```markdown
# <Plan title>

## Overview
The story: how it works today, what goes wrong or is missing, what this plan changes. One concrete example (a named person, order #123), reused in every task's Scenario.

## How it works
(skip for a small plan) A before -> after sketch of the main flow, in a few lines.

## Glossary
(skip when every term is common knowledge) One line per domain term, acronym or internal name used in the plan.

## Goal
What "done" looks like, as an outcome, not a list of steps.

## Repos and services
(only when more than one) Name, where it lives, what this plan changes in it.

## Assumptions
(skip when none) What the plan relies on without having verified it. If one is false, the plan changes.

## Database changes
(skip when none)

| # | Change | Needed by |
|---|--------|-----------|
| D1 | What changes and what it holds, in plain English. | Task 1 (creates it), Task 3 (reads it) |

**Order of migration:** what must land together or first.

## Impact
(skip when the plan changes nothing that already exists)

| What changes | Who reads or writes it | Where | Handling |
|--------------|------------------------|-------|----------|
| <concept> | <endpoint, job, service, message, SDK> | <repo and file> | Task N, or "no change needed, because ..." |

**Copies:** (when the plan adds a copy of something) each event that changes the original, and what the copy does.

**Existing data:** for each store the change touches: safe as is, needs moving (which task), or needs a transition path.

**Outside limits:** (when the plan picks a key, name or payload for a third-party system) its real limits and their source.

## Tasks

Task order: Task 1 -> Task 2 -> ... (only when it isn't a simple chain)

### Task 1: <short name>

**Scenario:** two to four lines: who does what, what happened before, what happens after.

**Goal:** what this task achieves on its own.

**Depends on:** earlier tasks or an outside condition; "none" for the first.

**Database:** (when it touches a D-number) each marked creates / reads / writes / relies on.

**Placement:** (backend code only) the module, the layer of each piece, any new port or route.

**Contract:** (when the task creates or changes something others call) the input and output shape, with its error cases.

**Decisions:** (when there is a real choice) per mechanism: what it uses (the named queue, job, table, index, lock or endpoint), on which data (table and columns, key, payload), when and where it runs (and what happens on failure, retry and restart), and what was rejected and why. Keep everything the approved card said.

**Rules:** (when something must always hold) one line each.

**Workflow:**

1. What gets built or changed, in order, in plain English.
2. ...

## Rollout and open questions
(skip when none) What the plan can't settle: each marked `[open]`, with what depends on the answer.

## Out of scope
- What this plan deliberately leaves out.
```

Put a blank line between every field and around every list and table, or Markdown runs them together. Leave out a field or section that doesn't apply; never write "N/A".

Tasks are listed in the order they are done. A task is small enough that "is it done?" has a yes or no answer; a workflow that keeps growing is two tasks.

## The sections

**Overview, How it works, Glossary.** A story with one example, not a list of mechanisms. Define a term only if the plan uses it.

**Scenario.** First in the task because it answers "what is this about?". A task with nothing visible (a migration) still says who or what is affected.

**Assumptions.** What the plan stands on unverified ("the auth service returns a stable user ID"). Most plans have one or two, or none. Don't invent them.

**Database changes.** All in one place, each with an ID and the tasks that use it; each task repeats its IDs on its `Database:` line and the two agree. All schema changes go in one early task, normally Task 1, the only task that creates a D-number. Say what happens to existing rows, under Impact. Plain English, no SQL.

**Contract.** The shape of a boundary, not how it works inside:

> **Contract:** `POST /payments/:id/retry`, no body. Returns `200` with `{ retryScheduledAt }`, or `409` if a retry is already pending.

**Workflow.** What gets built, in order. Naming a file or module to locate the work is fine; a function body is not. No decisions or rules repeated here.

> 1. Add a check before charging that looks up whether this payment already has a pending retry.
> 2. If one is scheduled, skip charging and log why.

### Writing a task's Placement

Where code goes is cheapest to correct before it exists. For backend work, follow the project's own layer rules, then `backend-clean-architecture`, and name the module, layer, port and route the task touches. Folders and files, not function names.

> **Placement:** application module `invoice` (new use case file `invoice_usecase`), port `mail` in common with `smtp` and `log` implementations in infrastructure, routes in the API group `controllers/billing/` (which also calls `payment`), behind the `customer` guard in `infrastructure/http`. The overdue rule goes in `shared/` because `reminder` needs it too.

- The module is a business noun (`invoice`), never an action (`send`) or a caller. New work goes in the existing module of its domain.
- Name each new port, repository and route. A repository for the service's own database needs no port; any other outside dependency does.
- Routes go in an API group named by how the API is called; a group may call several modules. In NestJS the controller lives in the module's own folder.

### Decisions and Rules

Together they are the task's **Approach**, the part the build and the verification hold the code to.

- A **Decision** is a choice where an alternative existed: the choice, the reason, what was rejected.
- A **Rule** is an invariant with no alternative ("both keys are written in one transaction"). If you can't say what was rejected, it is a Rule.

Decisions come from:

- **Talking to another service:** sync or async, the protocol, what the caller does while it waits.
- **Deferred or repeated work:** queue, scheduler or in-process timer; what happens on restart; whether it can run twice.
- **Where state lives:** database, cache or memory; who owns it.
- **Failure handling:** timeout, retry, fallback, what the caller sees (see "Failures to raise").
- **Reuse** of an existing module or library, and any **new dependency** (always called out).

How to decide: look at what the codebase already has to build on. Existing code shows what is available, not what is right; if the best choice differs from the nearby pattern, say so and why. With a real trade-off (cost, latency, a new dependency), the user chooses between two or three options with a recommendation.

> **Decisions:**
> - **Scheduling the retry:** a delayed job on the existing job queue, so retries survive restarts. An in-process timer was rejected: pending retries would be lost on restart.

Too vague: "use an appropriate async mechanism". Too far: `queue.add('retry', { paymentId }, { delay: 5000 })`.

### Failures to raise

These don't show in a demo and are business decisions as much as technical ones. When a task has one of these shapes, name the situation and the handling in its Decisions or Rules. If there is no good handling, say so in the plan; never leave it silent.

- **Lost response.** Service A calls service B. B does the work, but the response never reaches A (network drop, timeout, A restarts). A believes it failed; B believes it is done; the two now disagree, and a blind retry does it twice. Decide: an idempotency key so the call can be repeated safely; A records "pending" before calling, so it knows there is something to settle; a status lookup on B, or a reconcile job, that settles what is still pending. Every call that changes something in another service has this shape.
- **Data loss.** A queue message acknowledged before its work is done; data held only in memory when the process restarts; a migration that drops or rewrites data; an overwrite or delete with no way back. Say what is lost in the worst case and what prevents it.
- **Called twice.** Retries, redelivered webhooks, double clicks. Decide what the duplicate does and put it in the Contract.
- **Two at once.** Two requests on the same resource. Last-write-wins, or prevented, and by which mechanism. A lock only protects writers that use it: list every writer of that state, including existing code elsewhere, give them one mechanism, and read the data after the lock is taken.
- **Half done.** Several writes as one action: one transaction, or what happens on partial failure. An effect outside the database that can't be undone (an email, a vault delete, a call to another service) runs only after the commit, through an after-commit hook or an outbox.

A task that reads one row has none of these. Raise them only where they apply.

### Checking boundaries (the Impact section)

Each task looks inward; this check looks outward, once, when the plan changes something that already exists (the type or meaning of data, where it is stored, who owns it, an existing contract).

- **Readers and writers.** For each concept the plan changes, search every repo involved for everything that reads or writes it: endpoints, jobs, permission checks, messages, SDKs, test fakes. Search, don't recall. Each gets a task or a row with the reason no change is needed; a repo you couldn't search is marked `[not searched]`.
- **Copies.** For a copy the plan adds (a cache, an index, a denormalized column): every event that changes the original, and what the copy does. Each becomes a test case.
- **Shared storage.** When data kept apart per owner moves into one store, every key, lock, scan and delete is scoped by owner. A Rule, with a two-owner test case.
- **Outside limits.** Before choosing a key, name or payload for a third-party system, look up its real limits and write them down with the source.
- **Existing data.** For every store, not only the database: safe, needs moving, or needs a transition path.

Keep to what the search found. An empty check leaves the section out.

## Saving

Get the real date and time from the system (`date +%Y-%m-%d-%H%M`); never guess it. Save to `plans/<YYYY-MM-DD-HHmm>-<slug>.md` at the project root, where `<slug>` is three to six kebab-case words from the Goal (`2026-08-26-1430-add-payment-retry.md`).

## After saving

When `pm-assistant` or `course-correct` runs this, go on as that skill says. When the user asked for a plan directly, tell them where it is with a short recap (the Overview, the task names, the Impact rows) and stop until they have reviewed it.
