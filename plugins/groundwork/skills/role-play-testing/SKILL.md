---
name: role-play-testing
description: "Test a running system by choosing its user-facing flows from the plan and its verification (core flows first, flagging any never run end to end), then playing its real actors - customer, admin, new user, someone careless or malicious - through its real interfaces, and judging whether each outcome makes sense for that person. Every service the flows touch must be real. Finds what scripted end-to-end tests miss and produces a findings report that opens with a per-flow coverage table. Reports only, never fixes. Use when the user wants the feature tried the way its real users would ('role-play this', 'test it like a customer would'), or as the final check pm-assistant offers. Local or staging only, never production."
---

# Role-Play Testing

## What this is for

A scripted test checks only what someone thought to write down. It passes while a customer stares at a confusing error, hits a dead end, or sees another customer's data.

Here you stand in for the people who use the system: take an actor's role and goal, act through the real interfaces, and read what comes back the way that person would. The question is not only "did it return what the spec says?" but "did this person get what they came for, and should they have been able to do that?"

The result is a findings report. You fix nothing.

**Who you ask.** The coordinator: the agent that started you, or the user when you run this directly. Where this skill says ask or confirm, that is who answers.

## Step 1 - A safe target

- **Where it runs:** the URL, API or CLI, or how to start it locally. Unclear: ask.
- **Never production.** Local or staging only. If it looks like production, or you can't tell, stop and ask.
- **Effects that leave the system** (email, SMS, payments, third-party APIs) are stubbed or in test mode before you trigger them.
- **Accounts and data:** which test accounts and seed data to use per role. Create what is missing only through the system's normal paths.

## Step 2 - Choose the flows

Coverage comes from the feature, not from what you remember of it.

1. **Read what was planned and checked:** the plan in `plans/` and its `-verification.md` (follow any `Corrects:` chain to the newest). No plan: ask for the flows by name.
2. **List the flows,** numbered, each as what a person does: "an editor imports a .env file into an application", not "Task 6". A flow often spans several tasks and services.
3. **Say how each has been proven,** from the verification file's "Ran against" lines: `real stack` (end to end, every service real), `partial` (some stand-ins; name them), `never run`.
4. **Mark the core flows,** the ones the feature can't do without.

Then ask once which flows to test: core flows first and recommended, every flow that isn't `real stack` flagged.

## Step 3 - Cast the actors

For each chosen flow, work out who does it, from what you were told, the docs, the plan, and the roles and permissions in the code. For each actor:

- **Who they are** and what they can access
- **What they want to get done,** as a goal ("get a refund for a damaged order"), not a list of clicks
- **What they know:** a first-time user and a daily operator read the same screen differently

Include at least one actor off the happy path where the scope allows: someone careless (double-clicks, abandons halfway, odd values) or malicious (reaches for what isn't theirs). They find the most serious problems. Two to five actors; not the whole system.

**Every dependency is real.** Check that each service the flows go through runs for real. Effects that reach real people or money stay stubbed. A flow whose service can't run for real is `not run`, with the reason, never passed.

Show the flows, the cast, each actor's goal, the environment and any flow that can't run for real, in a few lines. Wait for a confirmation.

## Step 4 - Play each actor

One actor's goal at a time, in character:

- **Use only what they'd use:** the UI, public API or CLI, with their credentials. No admin access, database writes or internal endpoints to get them past a problem. Being stuck is a finding.
- **Know only what they'd know.** Decide the next step from what the system shows them. If you only knew what to do from the source, that is a finding.
- **Pursue the goal, not a script.** When the obvious path fails, try what a real person would: go back, retry, look for another route.
- **Press where real use goes wrong:** reload mid-flow, submit twice, use the back button, leave a required field empty, open a link meant for someone else.

Defaults for driving the interface (use the user's own tool instead when they have one that goes through the same real interface):

| Interface | Default tool | Observe with | Evidence |
|-----------|--------------|--------------|----------|
| API | `curl -i` (with `jq` if it helps) | the response, status and headers | the command log |
| UI | Playwright MCP, started with `--caps=devtools` | `browser_snapshot` | a trace for the whole session (and a video when someone non-technical will watch), plus screenshots only as listed below |
| CLI | the shell | the output | the command log |

For a UI, separate watching from keeping evidence:

- **Watch through `browser_snapshot`,** the page as text: quicker, cheaper, and what the actor goes by.
- **Let the browser record.** Pick the report's timestamp and slug first (Step 6) and run Playwright MCP with `--caps=devtools --output-dir role-play-reports/<YYYY-MM-DD-HHmm>-<slug>/`. Call `browser_start_tracing` once (and `browser_start_video` if wanted), add a `browser_video_chapter` at the start of each flow, and stop both after the last. Without the devtools capability, say once that the session won't be recorded and how to enable it, then carry on.
- **Screenshot only** a finding, a problem the snapshot can't show (broken layout, overlapping text, wrong colours), and the last step of each core flow.
- **`browser_network_requests` and `browser_console_messages`** when something goes wrong: many UI problems are a bad API response or a script error.

No way to reach an interface: say so; don't quietly test another one.

When actors affect each other, play that too: the customer places an order, the admin looks for it, the customer looks again.

Record each action and what came back as you go. When something blocks an actor, record it and carry on with what isn't blocked. Don't fix the system, its config or its data to get past it.

## Step 5 - Check the outcome

After each goal, step out of character:

1. **What the actor saw.** Did they get what they came for? Was it clear what happened and what to do next?
2. **What actually happened.** Does the system's state match what they were told? Read logs or the database, read-only. "Your order was placed" means little if no order exists, or two do.
3. **What should not have happened.** Could they see or do anything beyond their role? Did anything change that shouldn't have?

Now you may read code to explain a problem you observed. A problem you only suspect from reading code is reported as suspected, not as a finding.

## Step 6 - Write the report

Get the real date and time from the system (`date +%Y-%m-%d-%H%M`) and save to `role-play-reports/<YYYY-MM-DD-HHmm>-<slug>.md` at the project root, with the same timestamp and slug as the recording folder when a UI was recorded.

Evidence points to what was kept: the command log entry for an API or CLI step; for a UI step the screenshot file, or the trace and the action to look at (`npx playwright show-trace <file>`).

```markdown
# Role-Play Report: <what was tested>
Environment: <where this ran, and which version or commit if known>

Plan: plans/<plan file>, if there is one

## Coverage
| Flow | Core | Result | Evidence |
|------|------|--------|----------|
| <flow, as what a person does> | yes / no | works / broken / blocked / not run | <finding IDs, or the step that showed it works; for not run, why> |

## Summary
A few sentences. If a core flow isn't `works`, the first sentence names it. Then: could these actors get done what they came for?

## Actors and goals
| Actor | Goal | Outcome |
|-------|------|---------|
| <actor> | <goal> | achieved / achieved with difficulty / blocked |

## Findings

### F1: <short description>
**Severity:** high / medium / low

**Type:** bug / gap / usability

**Actor:** <who hit this>

**Steps:**
1. <what they did, specific enough to reproduce>

**Expected:** <what this actor should have gotten>

**Actual:** <what happened, with the exact message, status or state>

**Evidence:** <command log entry, screenshot file, or trace and action>

## Suspected, not confirmed
- What looks wrong but wasn't observed in the running system, and why.

## Not covered
- What this session didn't test inside the chosen flows.

## Left behind
- Test accounts, records or other data this session created.
```

Sort findings by severity:

- **High:** an actor can't reach a core goal, data is wrong or lost, or someone reaches what isn't theirs.
- **Medium:** reachable only with difficulty or a workaround, or the system misleads the actor.
- **Low:** friction that stops no one.

Types: **bug** (doesn't do what it is clearly meant to), **gap** (does what was built, but this actor needs something nobody built), **usability** (works, but this actor would struggle).

Coverage results: **works** (ran end to end through real services and the actor got what they came for), **broken** (a finding stops it or makes its result wrong), **blocked** (something outside the flow stopped it before it could be judged), **not run** (not tested, including when a service it needs could only run as a stand-in).

Leave out empty sections except `Coverage` and `Findings`. Nothing found: say so plainly, and make clear what that does and doesn't show. Don't delete what is under `Left behind` unless asked.

## After saving

Report where the report (and the recording folder) is, then: any core flow that isn't `works`, the high-severity findings, which goals were achieved. Then stop. What to do about the findings is the user's decision.
