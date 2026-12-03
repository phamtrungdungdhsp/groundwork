---
name: pair-development
description: "Use this when the user wants to plan a piece of coding work together, as a pair, and then have it built: 'let's plan this together and then build it', 'pair with me on the plan for X', 'I want to decide the tasks myself, then implement'. The same entry point as feature-development (it works out whether the work is new or already in progress in plans/ and resumes from there, and runs test-driven-development with an independent verify-change after every task), except that planning is done with the user through pair-planning instead of discovery, writing-plans and writing-test-plan, and it offers role-play-testing as a final check. Do NOT use when the user wants the plan written for them to review (that's feature-development), only wants to plan without building (that's pair-planning), or for a trivial one-step change."
---

# Pair Development

## What this is for

`feature-development` runs the whole kit, but its plan and test plan are written by the AI and reviewed afterwards. Some users would rather shape the plan themselves, in conversation, and then have it built without further ceremony. This skill is that flow: `pair-planning` → `test-driven-development` (with `verify-change` after each task) → optionally `role-play-testing`. Everything except the planning step and the final check works exactly as in `feature-development`.

## Step 1 — Figure out where this request actually stands

Do `feature-development`'s Step 1 as written: check `plans/` for related work (matching on topic, following any `Corrects:` chain), don't assume what you find is further along than it is, and confirm with the user when it isn't obvious. The only difference is where new or half-planned work goes:

- **Nothing related exists** → new work. Start at `pair-planning`.
- **A plan exists, but the test plan is missing or doesn't yet cover every task** → planning was interrupted. Continue `pair-planning` from the first piece that isn't written, without reworking what's already agreed.
- **A complete plan and test plan exist** → resume as `feature-development` says: find the first task that isn't done and verified, confirm it, and continue at Step 3 below (ask Step 3's question first if this work hasn't been asked it yet).

## Step 2 — Plan together

Run `pair-planning`. It replaces `discovery` → `writing-plans` → `writing-test-plan`, writes the plan and test plan piece by piece, and writes `plans/.groundwork-active` once the task list is agreed, as it describes.

Its single approval gate applies: the user approves the test plan themselves, by running the approve command where the tool has one, otherwise by a clear yes in the conversation. Never write the `Status:` line or run the approve command yourself. Don't start any code before the approval.

## Step 3 — One question before the first task

Right after the approval, before the first task starts, ask the user once whether to run `role-play-testing` as the final check when every task is built and verified. One short question, with a one-line reason when the feature has flows that cross several services (that is where it finds the most). Remember the answer for Step 5 and don't ask again.

## Step 4 — Build and verify, on its own

Exactly as in `feature-development`, Step 2, from the moment the test plan is approved:

- Run `test-driven-development` task by task, in the plan's order.
- After each task, `verify-change` runs in a fresh, independent agent (a separate agent where the tool has one, otherwise a fresh session) that gets only the plan, the test plan, the task to verify and the verification file path, never the diff or the implementer's reasoning. On failures, `test-driven-development` fixes them and a new fresh agent verifies again.
- Don't stop between tasks. Stop early only for the reasons `test-driven-development` lists.
- When every task is done and verified, run the clean-build check `test-driven-development` describes.

If the user said yes in Step 3, leave `plans/.groundwork-active` in place when the loop ends; Step 5 deletes it. If they said no, `test-driven-development` deletes it as usual.

## Step 5 — Role-play, then report

If the user said yes in Step 3, run `role-play-testing` now, against the local or staging system the test plan's "How to run and observe" describes. Its own checkpoints still apply: it confirms the target is safe and asks which flows to test and confirms the cast before playing anyone. It reports only; fixing what it finds is the user's call.

When it's done, or straight away if the user said no, report:

- where the verification file is, with a one-line recap (cases passed, any fail or not verified)
- where the role-play report is, if it ran, with any core flow that isn't `works` and the high-severity findings first
- any core flow that could only be marked not verified

Then delete `plans/.groundwork-active` if it is still there, because the chain is finished. If you stopped early anywhere above, leave it in place. If a tool call is ever blocked, stop and tell the user what you were doing. Don't look for another way to do it.
