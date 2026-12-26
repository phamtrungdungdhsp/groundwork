---
name: course-correct
description: "Make a small correction to work that already has a plan, test plan or code, without planning it all again: something in the plan turned out wrong, a case was missed, or the code doesn't do what the plan says. Shows the user short correction cards to approve once, then writes a correction plan and correction test plan that point back to the originals and hold only what changes, leaves the original files untouched, and builds and verifies like pm-assistant. Use when the user corrects work that already has a plan in plans/."
---

# Course Correct

## What this is for

Something turns out wrong mid-build or after it: a rule in the plan was mistaken, a case was missed, the code doesn't do what the plan says. A whole new plan is too heavy. Just editing the code is too light, because the plan and test plan would then describe something the code no longer does. Editing the old plan in place hides what changed, when and why.

So the original plan and test plan stay exactly as they are, and a **correction plan** and **correction test plan** are written next to them, each pointing back and holding only what changes. The history reads as a chain of files.

This follows `pm-assistant` (who does what, how to write to the user, how to build, decide and report). Only what differs is described here.

## Step 1 - Find what exists

Find the original plan and test plan in `plans/`, by topic. If one has a `Corrects:` line, or a later file corrects it, follow the chain: the newest correction is the current truth. Several chains could match: ask. No plan at all: there is nothing to correct; this is new work for `pm-assistant`.

Check for a `-verification.md` file and which tasks it shows as built and verified.

## Step 2 - What kind of correction

- **The plan is wrong:** the correction plan states the new truth for those parts.
- **The plan is right, the code is wrong:** a bug. The original stays valid and the work brings the code in line. If no case catches the bug, that is the real gap: the correction test plan adds it.
- **The test plan is wrong:** a case expects the wrong thing. The correction test plan replaces it; the correction plan is a few lines saying nothing else changes.

Then trace what it touches: which original tasks, Contracts, Decisions and test-plan IDs, and whether those tasks are built. Have `tech-lead` or `dev` read the code, as `pm-assistant` Step 2 requires. If the correction changes something other code reads or writes, search for those readers and writers: a fix to one path that misses a second path reading the same data is how a correction comes back.

## Step 3 - Is it small?

It is probably too big for a correction if it breaks one of the original Assumptions, changes the original Goal, changes a Contract others already depend on, or reworks most of the tasks. Tell the user what you found and let them decide; don't push on.

## Step 4 - The correction list, then one card at a time

Show the correction the way `pm-assistant` Step 3 describes: first the short list of what changes, approved; then one card per message. A correction with a single task skips the list. Two additions per card:

- **Changes:** how it relates to the original ("replaces the Contract of original Task 2", "amends step 3 of original Task 3", "new").
- In **Tests**, the original IDs it removes or replaces (`2.3 -> replaced by 5.1`), and the ones that must still hold.

The Scenario says what was wrong before and what is true after. After each card, stop and wait for the approval.

## Step 5 - Write the two files

Number the correction's tasks from the next number after the highest used in the original and any earlier correction (original has Tasks 1-4: the correction starts at Task 5), so test-plan IDs stay unique across the chain. Use a new timestamp and a slug that names the correction (`fix-retry-duplicate-handling`).

The correction plan follows `writing-plans`, with only what changes:

```markdown
# Correction: <short title>
Corrects: plans/<original-plan>.md

Earlier corrections: plans/<earlier-correction>.md (only if there are any)

## Overview
What was wrong and why this correction is needed.

## Goal
What is true once the correction is in.

## Tasks

### Task N: <short name>

**Changes:** how this relates to the original.

**Scenario:** what was wrong before, what is true after.

**Goal:** ...

(Depends on / Database / Placement / Contract / Decisions / Rules / Workflow: only the ones that change.)

## Impact
(only when the correction reaches beyond its own tasks)

## Unchanged
Everything in the original plan that isn't listed above stays as it is.

## Out of scope
- ...
```

The correction test plan follows `writing-test-plan`, covering only the correction's tasks:

```markdown
# Test Plan: <correction title>
Plan: plans/<same-timestamp>-<same-slug>.md

Corrects: plans/<original-test-plan>.md

## How to run and observe
Same as the original test plan, or only what differs.

## Removed or replaced
| Original ID | What happens | Why |
|-------------|--------------|-----|
| 2.3 | replaced by 5.1 | ... |
| 2.4 | removed | ... |

## Still must hold
Original IDs that stay valid but sit close to the change, so they are checked again. IDs only.
- 2.1, 2.2

## Task 5: <task name>

### 5.1 <case title>
...
```

Leave out `Removed or replaced` and `Still must hold` when empty. Never edit the original files, and never reuse or renumber an original ID. Then write `plans/.groundwork-active` naming the correction plan and its test plan.

## Step 6 - Build, verify, report

As `pm-assistant` Steps 5 and 6, with two things specific to a correction:

- The tests for IDs under `Removed or replaced` are deleted or replaced, so no test guards behavior that was dropped.
- The whole test suite runs, not only the new tests. A failure outside the correction is a regression to look into, not a test to edit.

The report also lists the `Still must hold` results and the full-suite result.
