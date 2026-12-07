---
name: role-play-testing
description: Test a running system by choosing its user-facing flows from the plan and its verification (core flows first, flagging any never run end to end), then playing its real actors - customer, admin, new user, someone careless or malicious - and doing what they would do through its real interfaces, then judging whether each outcome makes sense for that person. Every service the flows touch must be real. Finds the issues and gaps scripted end-to-end tests miss, and produces a findings report that opens with a per-flow coverage table. Reports only, never fixes. Use when the user wants the feature tried out the way its real users would ('role-play this', 'test it like a customer would'), or as the final check pair-development offers. Runs against a local or staging system, never production.
disable-model-invocation: false
---

# Role-Play Testing

## What this is for

A scripted end-to-end test can only check what someone already thought to write down. It will happily pass while a customer stares at a confusing error, hits a dead end, or sees another customer's data, because nobody wrote an assertion for that.

In this skill, you stand in for the people who use the system. You take on a real actor's role and goal, do the real actions through the real interfaces, and read what comes back the way that person would. The question isn't only "did it return what the spec says?" but also "did this person get what they came for, and should they have been able to do that?"

The result is a findings report. You report what you find and the user decides what to do about it, so don't fix anything during a session.

## Step 1 — Confirm the target is safe

These are real actions with real effects, so settle this before doing anything else:

- **Where it runs:** find out how to reach the system: its URL, API, CLI, or how to start it locally. If that isn't clear, ask.
- **Never production:** only test a local or staging system. If the target looks like production, or you can't tell, stop and ask. Don't go ahead on the assumption that it's safe.
- **Effects that leave the system:** check whether actions here can reach real people or real money, such as emails, SMS, payments, or third-party APIs. If they might, confirm they're stubbed or in test mode before triggering them.
- **Accounts and data:** find out which test accounts and seed data to use for each role. Only create what's missing if the system allows it through its normal paths.

## Step 2 — Choose the flows to test

Coverage should come from the feature, not from what you happen to remember about it. So before casting anyone, list what the feature lets people do and how much of that has really been proven.

1. **Read what was planned and checked.** Find the plan in `plans/` for the feature being tested, and its `-verification.md` if there is one (follow any `Corrects:` chain to the newest correction). If there is no plan, ask the user to name the flows, and still show the list back before starting.
2. **List the flows.** Write a numbered list of user-facing flows, each phrased as what a person does: "an editor imports a .env file into an application", not "Task 6". One flow often spans several tasks and several services.
3. **Say how each flow has been proven so far,** from the verification file's "Ran against" lines and the test plan:
   - `real stack`: run end to end, through every real service
   - `partial`: checked, but some services were stand-ins; name them
   - `never run`: only unit tests, or not checked at all
4. **Mark the core flows,** the ones the feature can't do without.

Then ask the user which flows to test, once, as one multi-select question: core flows first and recommended, and every flow that isn't `real stack` flagged. If the list is too long for a single question, show the numbered list and ask which numbers. Don't turn it into a run of open questions.

## Step 3 — Cast the actors for the chosen flows

For each chosen flow, work out who does it, from what the user told you, then from docs, the plan, and the roles and permissions in the code. For each actor, write down:

- **Who they are** and what they can access
- **What they're trying to get done**, as a goal taken from the flow rather than a list of steps ("get a refund for a damaged order", not "click Orders, click Refund")
- **What they know**, since a first-time user and a daily operator read the same screen very differently

Include at least one actor who doesn't follow the happy path when the scope allows it: someone careless who double-clicks, abandons halfway, and enters odd values, or someone malicious who tries to reach what isn't theirs. These actors often find the most serious problems.

Keep the cast to the chosen flows, usually two to five actors. Don't try to cover the whole system.

**Every dependency is real.** List the services the chosen flows go through and check that each is running for real, not as a mock or stand-in. Effects that reach real people or real money stay stubbed, as Step 1 says, and that's fine. If a service can't run for real, the flows that need it are `not run`, with the reason. Never count them as passed.

Show the user the flows, the cast and each actor's goals in a few lines, along with the environment you'll use and any flow that can't run for real. Then stop and wait for them to confirm or adjust it.

## Step 4 — Play each actor

Work through one actor's goal at a time, and stay in character:

- **Use only what they'd use.** That means the UI, public API, or CLI, with that actor's credentials. Don't use admin access, direct database writes, or internal endpoints to get an actor past a problem. Being stuck there is a finding.
- **Know only what they'd know.** You've probably read the code, but they haven't. Decide what to do next from what the system shows them. If you only knew what to do because you've seen the source, record that as a finding.
- **Pursue the goal, not a script.** If the obvious path fails, try what a real person would try next: go back, retry, or look for another route.
- **Press where real use goes wrong.** Where it fits the actor, reload mid-flow, submit twice, use the back button, leave a required field empty, or open a link meant for someone else.

Drive the real interface with these defaults. If the user already uses another tool that goes through the same real interface (Claude in Chrome, Cypress, Postman), use theirs instead:

| Interface | Default tool | Observe with | Evidence |
|-----------|--------------|--------------|----------|
| API | `curl -i` (pipe to `jq` if it helps) | the response, status and headers | the command log |
| UI | Playwright MCP, started with `--caps=devtools` | `browser_snapshot` | a trace (and a video when someone non-technical will watch it) recorded for the whole session, plus screenshots only where listed below |
| CLI | the shell | the output | the command log |

For a UI, keep it fast by separating watching from keeping evidence:

- **Watch through `browser_snapshot`, not screenshots.** It returns the page as text (buttons, fields, messages), which is quicker and cheaper to read, and it is what the actor goes by anyway.
- **Let the browser record.** Before the first actor, pick the report's timestamp and slug (Step 6) and make sure Playwright MCP runs with `--caps=devtools --output-dir role-play-reports/<YYYY-MM-DD-HHmm>-<slug>/`. Call `browser_start_tracing` once (and `browser_start_video` if a video is wanted), add a `browser_video_chapter` at the start of each flow, and call `browser_stop_tracing` / `browser_stop_video` after the last one. Every action in between is captured with no extra steps. If the server runs without the devtools capability, tell the user once that the session won't be recorded and how to enable it, then carry on.
- **Take a screenshot only** for a finding, for a problem the snapshot can't show (broken layout, overlapping text, wrong colours), and at the last step of each core flow. Save them in the same folder.
- **Use `browser_network_requests` and `browser_console_messages`** when something goes wrong: many UI problems are really a bad API response or a script error, and these show it faster than a picture.

If you don't have a way to reach an interface, tell the user rather than quietly testing a different one.

When actors affect each other, play that too. After a customer places an order, switch to the admin and see whether it appears correctly, then switch back and see what the customer now sees.

Record each action and what came back as you go, because the report needs exact steps and evidence.

If something blocks an actor, record it and carry on with whatever isn't blocked. Don't fix the system, change its config, or edit its data to get past it.

## Step 5 — Check the outcome

After each goal, step out of character and check three things:

1. **What the actor saw.** Did they get what they came for? Was it clear what happened and what to do next? Would an error message help this person?
2. **What actually happened.** Check that the system's state matches what the actor was told, using read-only access to logs or the database if you have it. "Your order was placed" means little if no order exists, or if two do.
3. **What should not have happened.** Could this actor see or do anything beyond their role? Did anything change that shouldn't have?

This is also when to read code, if it helps explain a problem you've already seen. Findings come from what you observed in the running system. A problem you only suspect from reading code goes in the report marked as suspected, not as a finding.

## Step 6 — Write the report

Get the real current date and time from the system (e.g. run `date +%Y-%m-%d-%H%M`), then save to:

```
role-play-reports/<YYYY-MM-DD-HHmm>-<slug>.md
```

Create the directory at the project root if it doesn't exist. `<slug>` is a short kebab-case name for what was tested. If a UI was recorded, use the same timestamp and slug as its folder, so the report sits next to `role-play-reports/<YYYY-MM-DD-HHmm>-<slug>/`.

Evidence in the report points to what was kept: the command log entry for an API or CLI step, and for a UI step the screenshot file, or the trace with the action to look at (open it with `npx playwright show-trace <file>`).

```markdown
# Role-Play Report: <what was tested>
Environment: <where this ran, and which version or commit if known>

Plan: plans/<plan file>, if there is one

## Coverage
| Flow | Core | Result | Evidence |
|------|------|--------|----------|
| <flow, as what a person does> | yes / no | works / broken / blocked / not run | <finding IDs, or the step that showed it works; for not run, why> |

## Summary
A few sentences. If any core flow isn't `works`, the first sentence names it. Then: overall, could these actors get done what they came for? What's the most important thing to know?

## Actors and goals
| Actor | Goal | Outcome |
|-------|------|---------|
| <actor> | <goal> | achieved / achieved with difficulty / blocked |

## Findings

### F1: <short description of the problem>
**Severity:** high / medium / low

**Type:** bug / gap / usability

**Actor:** <who hit this>

**Steps:**
1. <what they did, specific enough to reproduce>
2. ...

**Expected:** <what this actor should have gotten>

**Actual:** <what happened, with the exact message, status, or state>

**Evidence:** <command log entry, screenshot file, or trace and action>

### F2: ...

## Suspected, not confirmed
- Anything that looks wrong but wasn't observed in the running system, and why.

## Not covered
- Anything else this session didn't test inside the chosen flows (flows that weren't run are already in Coverage).

## Left behind
- Test accounts, records, or other data this session created.
```

Sort findings by severity, using these meanings:

- **High** — an actor can't achieve a core goal, data is wrong or lost, or someone can reach what isn't theirs.
- **Medium** — the goal is achievable, but only with difficulty or a workaround, or the system misleads the actor.
- **Low** — friction that doesn't stop anyone.

And these types:

- **Bug** — the system doesn't do what it's clearly meant to do.
- **Gap** — it does what it was built to do, but nobody built something this actor needs.
- **Usability** — it works, but this actor would struggle to understand or use it.

Coverage results mean:

- **works** — the flow ran end to end through real services and the actor got what they came for.
- **broken** — it ran, and a finding stops it or makes its result wrong.
- **blocked** — something outside the flow stopped it before it could be judged (an account couldn't be set up, an earlier step failed).
- **not run** — it wasn't tested, including when a service it needs could only run as a stand-in.

Leave out sections with nothing in them, except `Coverage` and `Findings`. If you found nothing, say so plainly, and make `Coverage` and `Not covered` clear about what that result does and doesn't show.

Don't delete the data listed under `Left behind` unless the user asks.

## After saving

Tell the user where the report (and the recording folder, if there is one) was saved, then give a short recap: first any core flow that isn't `works`, then the high-severity findings, then which goals were achieved. Then stop. Which findings matter and what to do about them is the user's decision.
