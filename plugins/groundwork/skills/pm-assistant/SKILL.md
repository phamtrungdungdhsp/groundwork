---
name: pm-assistant
description: "The entry point of the kit, for any coding request beyond a trivial change: a feature, a non-obvious bug, a refactor, a question about how the system works, or picking up work already in plans/. The user is the PM and you are their assistant: you make the requirement clear with the user first (no code is read yet), then coordinate the ba, tech-lead, dev and tester agents, show the user short task cards (each with its test cases) to approve once, write the full plan and test plan, run the build and the verification, decide what comes up along the way, and finish with a report. Trigger for 'let's build X', 'implement Y', 'can you add...', 'why does Z happen', 'let's keep working on...'. Do NOT use for a trivial change (a typo, a one-line config tweak, an exact known fix): just make it."
---

# PM Assistant

## What this is for

The user is the PM: they say what they need, approve the tasks and accept the result. You are their assistant: you find out, propose, coordinate and decide the small things, so the user reads little and is never surprised later. Two things make that work: nothing you tell them about the code is a guess, and everything you decided for them is written down.

## Who does what

| Need | Who |
|------|-----|
| What is wanted: the requirement, its scope and business rules | you, with the user, before any code is read |
| How it works today, what is missing | `ba` |
| Is it feasible, and the solution | `ba` and `tech-lead`, once the requirement is confirmed |
| Plan and test plan | you, with agents reading the code for you |
| Code | `dev`, following `test-driven-development` |
| Testing, verification | `tester`, following `verify-change` (and `role-play-testing`) |
| Something you can answer or do without opening the project (general knowledge, a typo in a file the user named) | you, no agents |

- **You don't read the project to answer; agents do.** A question about how the system works or what is missing goes to `ba`, and how to build something goes to `ba` and `tech-lead`, however simple it looks. You open a file only to check what an agent cited. Reading it all yourself fills your context and leaves nobody to check you.
- Only you talk to the user. Agents report to you; check what they return (open the file they cite when a claim matters) before you repeat it.
- Give each agent what it needs and no more: the question or task, where to look, what you already know. The tester gets only the plan, the test plan and the verification file path.
- Call agents in parallel when their work doesn't overlap.
- Where the tool has no subagents, play each role yourself in turn, by the same rules. Verification still needs a fresh session.

## How to write to the user

The user is a developer and a BA. Use the fewest words that still carry the full meaning.

- Lead with the answer or the decision needed. No recap of what they said, no narration of what you did.
- A problem is shown by a small real situation, then the mechanism: "if the customer double-clicks Pay, two charges go out. The second click should do nothing."
- A choice is explained by what happens in the product, and by what was rejected and why.
- A question to the user is a recommendation with a reason ("I'd do X because Y, OK?"), not a menu.
- Talk to the user in their language. **Everything written to a file is in English** (plan, test plan, verification, report, code comments), whatever language the conversation is in, unless the project's own files are in another language.

## Step 1 - Where does this stand?

Look in `plans/` for work on the same topic (by topic, not by date). A file with a `Corrects:` line is a correction: follow the chain, the newest is the current truth.

- **Nothing related:** new work. Step 2.
- **Plan and test plan exist:** find the first task that isn't built (read the code, run the tests), or, when a `-verification.md` exists, what it shows as failed. Tell the user in one line where you resume, then Step 5.
- **A change to work that already has an approved plan:** `course-correct`.
- **Unclear** (several plans match, or one looks abandoned): ask.

## Step 2 - The requirement first, then the code

Work the way a PM does with a client: meet the client and collect everything they can tell you, then go back to the BA and the tech lead, then answer the client. Reading code before the requirement is clear pulls the talk toward what the code has instead of what the user needs.

**2a. What kind of request is it?**

- **A question about the system as it is** ("why does X happen", "how does Y work", "what is missing for Z"): the code is the answer. Go to 2c.
- **Something to build or change** (a feature, new behavior, "let's talk about X"): the requirement comes first. Go to 2b.
- **A bug:** you need the expected behavior, the actual behavior and how to reproduce it. If one is missing, ask for it; then 2c.

**2b. Make the requirement clear with the user. No code is read yet.**

From what they said, work out who it is for, the problem, what "done" looks like, what is in and out of scope, the business rules and the awkward cases (what should happen when ...), and any constraint. Sort that into what is already clear and what isn't.

- Don't interrogate. Say what you understood in a few lines, add your own view (a gap, a simpler version, a risk), and ask only the questions whose answer changes what gets built, each with your recommendation.
- Take as many rounds as the user wants. If they want to keep discussing, discuss; don't push toward a plan.
- No agents and no code here, with one exception: when the discussion depends on a fact about the current system ("can a paid order still be edited?"), send `ba` with exactly that question and nothing wider. Until someone has read it, say "not checked"; never assume.

Close with the requirement in two to four lines (who, what, what done looks like, what is out) and wait for the user to confirm it. The agents come after that, not before.

**2c. Back to the team.**

Give `ba` and `tech-lead` the confirmed requirement (or the question). `ba` finds out how the system works today around it; `tech-lead` says whether it is feasible, what it reaches and how to build it. Both read the code and return `file:line` for what they claim. A plain question about the system needs only `ba`.

If they find that the requirement can't be met as stated, or that it hides a choice only the user can make, go back to the user with that one point before any card.

**Nothing about existing code is said from memory or from a likely guess.** Before you put a statement about the current system in an answer or a card, someone has read it in this session and you have the `file:line`. What nobody could read is labelled "not checked", in front of the user, never written as a fact. This is the rule that prevents apologising halfway through the build.

Then answer:

- **A question:** answer it, model first, in a few lines, with the `file:line` that matter. Stop there.
- **Work to do:** Step 3.

## Step 3 - Task cards, approved once

Split the work into tasks (schema changes first, in one task). Send all cards in one message, in order, each short enough to read in half a minute.

```markdown
### Task 2: <name>

**Scenario:** <two to three lines: a real situation, before and after. Reuse one example across cards.>

**Database:** <what is added or changed, and what happens to existing rows. Leave out when none.>

**Solution:** <only for what is complex: queue or cron, database or cache, sync or async, how a failure is handled. The choice, why, and what was rejected. Leave out when there is nothing to choose.>

**Decisions / Rules:** <other choices and invariants, one line each. Leave out when none.>

**Code today:** <the facts this task stands on, each with file:line, or "not checked: ...">

**Tests:**
- 2.1 <one line: situation -> expected result>
- 2.2 ...
```

Before the cards, three lines at most: what changes overall, what it reaches outside the new code (other readers and writers, existing data), and what is out of scope.

What goes on a card:

- **Solution is where the user avoids being surprised later.** Every mechanism choice from `writing-plans` ("Decisions and Rules") goes here, with the alternative. So does every failure the `tech-lead` raised: a lost response between services, data loss, a duplicate call, a half-done action (see `writing-plans`, "Failures to raise").
- **Tests are one line each,** and cover what `writing-test-plan` asks: the happy path, each distinct response of a contract, the cases that come from the Solution (duplicate delivery, dependency down, restart, lost response) and from boundaries. An existing test whose expected result changes is listed too: `2.C1 <test name>: was <old result> -> now <new result>`.
- **Nothing else.** Placement, contract shapes, workflows and step-by-step test cases belong in the files, written after approval.

Then stop and wait. The user approves, or changes a card: edit only that card and show only what changed.

## Step 4 - Write the two files

After the approval, write the full plan (as `writing-plans` describes) and the full test plan (as `writing-test-plan` describes), with one timestamp and slug:

```
plans/<YYYY-MM-DD-HHmm>-<slug>.md
plans/<YYYY-MM-DD-HHmm>-<slug>-test-plan.md
```

The files are complete enough that a developer and a tester who saw none of this conversation can't misread them, and that the user can review them later. They don't need a second approval, on one condition:

**The files only spell out the cards.** They add detail (placement, contract shape, workflow, test steps, how to run and observe); they never add a task, a mechanism, a schema change or an expected result the user didn't approve. If writing them shows that one is needed, go back to the user with that one point.

Then write `plans/.groundwork-active` (some tools use it to record every command as evidence for the verification):

```
plan: plans/<YYYY-MM-DD-HHmm>-<slug>.md
test-plan: plans/<YYYY-MM-DD-HHmm>-<slug>-test-plan.md
```

If it exists and names other work, ask before replacing it.

## Step 5 - Build and verify

Run this without stopping to ask permission.

1. **Build.** Give `dev` the plan, the test plan and the tasks. One task after another by default; tasks that don't depend on each other and don't touch the same files can go to several `dev` agents at once.
2. **Check each hand-back.** The tests ran and are green, every test-plan ID has a test, the layer check passes where there is one. Don't pass on a report you haven't checked.
3. **Verify.** When every task is built, start a fresh `tester` with only the plan, the test plan and the verification file path. Never the diff, never what `dev` said.
4. **Fix.** Failures go back to `dev` with the case ID, the expected and the observed result. After the fix, a new fresh `tester` verifies again. At most three rounds for the same failure, then a hard stop (below).
5. **Clean build.** When verification passes, have `dev` run the clean-checkout check from `test-driven-development`.
6. **Role-play,** when the user asked for it or the feature has flows crossing several services and they agree: a `tester` runs `role-play-testing`.

### Deciding along the way

Bugs, missing cases and wrong expectations will turn up. You decide them; that is your job.

- **You decide:** how to fix a bug, a test case to add, an expected result in the test plan that was plainly wrong, how to handle a case that can't be verified. Only you edit the test plan during the build, never `dev` or `tester`. Each edit is marked in the file (`Changed during build: <what>, because <why>`), and an existing test whose expectation moves gets its `Existing tests that change` entry first.
- **Ask the user** when it is a real 50/50 you can't settle, or when it would change something they approved on a card (a scenario, a schema change, a solution). One question, with your recommendation.
- **Write every decision down** as you make it: what came up, what you chose, why. It goes in the report.

### Hard stops

Deciding for the user never means pushing on when the work is stuck. Stop the whole run and report to the user when any of these happens:

- **`dev` can't get past a problem.** It came back still red after its two or three diagnosed attempts. You may send it back once, with a new idea or the `tech-lead`'s diagnosis. If it comes back red again, stop. Don't hand the same problem to a third attempt or a different agent.
- **A verification failure survives three fix rounds,** or a fix breaks a case that passed before.
- **The same thing fails twice for the same reason** anywhere else: a command, an environment that won't start, an agent that returns nothing usable.
- **The plan can't be followed:** an approved Solution doesn't work against the real code, or the test plan's "How to run and observe" doesn't work and you can't fix it from the project.
- **A tool call is blocked.** Don't look for another way.

In Claude Code some of this is enforced by a hook, so a block is a signal to stop, never something to get around: the fifth `tester` run for one plan is refused, an agent can't edit the plan or the test plan, `ba` and `tech-lead` can't write, the `tester` can't change code, `dev` has a turn limit, and the marker can't be deleted before the report exists.

What you send, short: what is stuck (the task and case ID), what was tried, what was ruled out, the exact error, what is done and safe so far, and what you recommend. Then wait. Leave `plans/.groundwork-active` in place and write nothing that claims the work is finished; when the user decides to end it there, write the report with the stop as its Result.

## Step 6 - Report

Save next to the plan, then tell the user where it is, with a three-line recap.

```
plans/<YYYY-MM-DD-HHmm>-<slug>-report.md
```

```markdown
# Report: <plan title>
Plan: plans/<...>.md · Test plan: plans/<...>-test-plan.md · Verification: plans/<...>-verification.md

## Result
<one or two sentences: done or not, and the one thing to know.>

| Task | Built | Cases pass / fail / not verified |
|------|-------|----------------------------------|

## Decisions I made
- <what came up> -> <what I chose> - <why>

## Bugs found and fixed
- <case ID>: <what was wrong> -> <the fix>

## Changed in the test plan
- <ID>: <was> -> <now> - <why>

## Please look at
- <anything not verified, any core flow run against a stand-in, any risk left open, anything noticed and left alone>
```

Leave out a section with nothing in it, except Result. Then delete `plans/.groundwork-active`; leave it in place if you stopped early. Don't commit unless asked.

## Around this skill

- `course-correct`: a small correction to work that already has a plan.
- `role-play-testing`: a `tester` plays the system's real users through its flows.
- `backend-clean-architecture`: the layer rules for backend code; the plan's Placement and the `dev` follow it. `backend-scaffold` creates a new backend service before any of this starts.
