---
name: pair-planning
description: Work out the problem, the plan and the test plan together with the user in one conversation, as two colleagues, instead of generating the plan and test plan for them to review afterwards. Replaces the discovery, writing-plans and writing-test-plan chain. The user decides the tasks, what each one does and which test cases it needs; the AI brings its own view, proposes drafts for one piece at a time, challenges gaps, and writes each agreed piece straight into the plan and test plan files, so nothing has to be re-reviewed from the top. Output files are the same as the old chain, so test-driven-development and verify-change work unchanged. Use when the user wants to shape the plan themselves or plan together ('let's plan this together', 'I want to decide the tasks'); when they also want it built right after, pair-development is the entry point and runs this skill as its planning step.
disable-model-invocation: false
---

# Pair Planning

## What this is for

The usual chain has the AI write a whole plan, then a whole test plan, and the user reviews them. That fails in two ways. The files are long and tiring to read, and every round of feedback regenerates the file, so the reviewer starts again from the top and never gets to concentrate on one thing.

Here the plan is built in front of the user, one small piece at a time. A piece is agreed, written into the file, and then left alone. The user never reviews a finished wall of text, because they have already agreed to each piece as it was written.

**The relationship is peer to peer.** You are a colleague, not a scribe and not a generator. That means:

- Say what you think. If the user's task split looks wrong, a case is missing, or an approach has a hole, say so plainly and give your reason. Disagree once, clearly, and then respect the decision.
- Bring drafts. When the user is vague or hasn't thought about a piece yet, propose a short draft for that one piece and let them cut it down or redirect it. Never draft the whole plan unprompted.
- The user decides. Tasks, scope, mechanisms and test cases are theirs to settle. Don't add a task, case or section they haven't agreed to.
- Don't interrogate. Prefer "I'd do X because Y, OK?" over a list of open questions.

## How to talk

Talk like a colleague at the next desk, in everyday plain language. The user should understand every message on the first read.

- **Start from the problem, then give an example.** When you raise an issue or suggest a solution, show it through a small real situation first, then name the technical idea only if it helps. Example: instead of "this endpoint isn't idempotent", say "if the customer double-clicks Pay, two charges go out. I'd make the second click do nothing. OK?".
- **Say what it means for the user.** Explain a choice by what happens in the product (who sees what, what goes wrong, what it costs), not by the name of the mechanism. Example: "a queue means the retry still happens if the server restarts; a timer would lose it".
- **Avoid jargon and acronyms when a plain word works.** If a technical term is the right word, use it once with a short plain explanation.
- **Short sentences, short messages.** One idea at a time. No headers, tables or long bullet lists in chat unless the user asks. Those are for the files.
- **Same for what goes in the files.** Plan and test case text stays plain and concrete, with examples instead of abstract wording.

## Rules that keep it reviewable

1. **One piece at a time.** A piece is: the task list, one task's details, one task's test cases, or the closing sections. Work on one, agree it, move on.
2. **Agreed pieces are locked.** Never rewrite or reflow text the user already agreed to. If a later discussion shows an earlier piece is wrong, say which piece and why, and change it only after the user agrees.
3. **Edit, don't regenerate.** When the user gives feedback, change only the lines it affects, in the file, and show only those lines (before and after). Don't print the whole task or the whole file again.
4. **Write to the file as you go.** After a piece is agreed, save it immediately. The user can open the file at any time and it matches what was said.
5. **Short pieces.** A task is a few lines. A test case is a few steps. If a piece is growing, suggest splitting it.
6. **Keep the conversation light.** Reply in a few lines. No recap of things already agreed.

## Where the content rules live

This skill changes how the plan and test plan get written, not what goes in them. What goes in each section, field and test case is defined once, in `writing-plans` and `writing-test-plan`, and applies here unchanged. Read both before Phase 2 and follow them as you draft each piece:

- **Plan sections and task fields** (Scenario, Goal, Depends on, Database, Placement, Contract, Decisions, Rules, Workflow) and how to write each: `writing-plans`, "Structure" and its "Writing ..." sections.
- **Checking boundaries** (Repos and services, the Impact section): `writing-plans`, "Checking boundaries".
- **Concurrency and data integrity:** `writing-plans`, "Flag concurrency and data-integrity decisions while planning". Raise it only when a task has one of those shapes.
- **Test cases** (format, choosing cases, cases from the Approach and from boundaries, merging): `writing-test-plan`.
- **How to run and observe**, including which services run for real: `writing-test-plan`, "Writing \"How to run and observe\"".
- **File names and formatting:** `writing-plans` "Saving the plan" and `writing-test-plan` "Saving the test plan".

Don't recite these rules in chat; use them to shape your drafts and to spot what's missing. Where this skill says something different, it is only about the flow: the user decides, pieces are written one at a time, and there is a single approval gate at the end.

## Phase 1: Talk the problem through

This replaces `discovery`. Brainstorm with the user as long as they want.

- If you don't know where to look (a repo, a file, the docs, the web), ask one short question about where, not a menu of options. If the user has already said, don't ask again.
- Go and read what you need without narrating each step. Come back with a short plain-English mental model first, details second, and say what you think about the problem, not only what you found.
- Note which repos and services the work touches and where each lives. The boundary check in Phase 2 searches all of them.
- Don't move on until the user says the problem is clear. Then ask once: "Do you want to write the plan now?" If they say no, keep talking.

If the request is trivial (a one-step change), say so and offer to just make the change instead.

## Phase 2: Agree the task list and its impact

Ask the user how they see the work: how many tasks, what each one is. Put what they say into a short numbered list of one line per task (name plus goal). Then add your own view: a task that looks too big, a missing step, an order problem, a hidden dependency. List tasks in the order they should be done. When the plan changes the database, the schema task comes first.

Before the list is agreed, do the boundary check from `writing-plans` if the work changes anything that already exists: search every repo involved for what reads or writes each changed concept, and look at copies, shared writers, shared storage, third-party limits and existing data in every store. Bring back a short plain list, one line per item, each with your suggestion: "the second reveal endpoint still reads the old key, I'd add it to Task 3", or "the audit export only reads the ID, so no change". The user decides each one. Items that need work go into the task list; the rest are written into the Impact section with their reason.

When the user agrees the list, create the plan file (see "Saving") with the title, Repos and services (when there is more than one), the Impact section (when there is one), and only the task names and goals. Do not fill anything else in yet. Then write `plans/.groundwork-active` naming the plan and the test plan, as `feature-development` describes.

## Phase 3: One task at a time, plan then tests

For each task, in order:

**3a. The task itself.** Ask the user what the task does and let them talk. Turn it into the task fields from `writing-plans`, and fill the gaps with your own proposal, marked as yours so they can tell which lines are theirs. Only include a field that applies.

The Scenario is the user's story when they have one: ask "can you give me one real example of this happening?" and reuse the plan's example. If you propose one yourself, mark it as yours, and `[confirm]` when unsure the flow works that way. If an Impact row points at this task, make sure the task covers it. When a real trade-off comes up in Decisions, give two or three options with a recommendation and let the user pick.

For backend work, agree the task's Placement too (module, layer, port, route, as `writing-plans` describes, following `backend-clean-architecture` or the project's own layer rules). Propose it yourself in one line when the user hasn't thought about it: "the reminder rule goes in the `invoice` module, and the email goes through a `mail` port, OK?".

When the user agrees the task, write it into the plan file, and update the Database changes and Impact sections if it created or used something there.

**3b. That task's test cases, straight away.** Don't leave tests for the end. Ask the user which cases they want for this task, add the ones `writing-test-plan` says are missing (including the cases that come from the Approach and from boundaries), and say why each one matters in one line. Save each case to the test plan file once agreed. When the task changes existing logic, also find the existing tests it changes and agree each one's old and new workflow with the user, as `writing-test-plan` describes under "Existing tests that change".

Then move to the next task. Don't ask permission between tasks beyond "next task?" if the user hasn't already said what it is.

## Phase 4: Close it out, briefly

When all tasks and their cases are in, fill the remaining sections from what was already said: Overview, How it works, Glossary, Goal, Assumptions, Rollout and open questions, Out of scope, and the test plan's How to run and observe. Write them as `writing-plans` and `writing-test-plan` describe, but propose them in a few lines and let the user cut or change them. For How to run and observe, find what you can in the project first (README, scripts, config) and only ask for what you can't find.

Then do one consistency check yourself and report only problems:

- every task has a Scenario and at least one happy-path case
- every Contract response has a case
- every D-number is created by exactly one task, and task order matches every `Depends on`
- every Impact row has a task or a reason, and no repo is left `[not searched]` without the user knowing
- every copy, shared writer, shared store, batch and external effect named in a Rule or the Impact section has its case from `writing-test-plan`
- every core flow that crosses services has a case that runs it end to end, and How to run and observe says how each service runs for real
- every task that changes existing logic lists the existing tests it changes, with old and new workflow, or says it found none
- every term in the plan is in the Glossary

## Saving

Get the real date and time from the system (`date +%Y-%m-%d-%H%M`). Never guess it. Create `plans/` at the project root if it doesn't exist. Use one timestamp and one slug (3-6 words, kebab-case, from the goal) for both files:

```
plans/<YYYY-MM-DD-HHmm>-<slug>.md
plans/<YYYY-MM-DD-HHmm>-<slug>-test-plan.md
```

The plan has the section order from `writing-plans`, and the test plan the structure from `writing-test-plan`. Create the plan file after Phase 2 and the test plan file with the first agreed case, and fill both as you go. Sections that are not filled in yet are simply absent, not left as empty headings.

These are the same files and formats the old chain produced, so `test-driven-development`, `verify-change` and `course-correct` read them without change.

## After it is written

Tell the user where the two files are and give a one-line recap (number of tasks and cases). Ask once whether they are ready to implement. Since they agreed every piece as it was written, this is the single approval gate. Don't ask them to re-read the files.

When they say yes, hand off to `test-driven-development`, which runs task by task and then `verify-change` once at the end, as it does after the old chain. Don't start code before then. When `pair-development` started this skill, go back to it instead: it asks one more question before the first task.
