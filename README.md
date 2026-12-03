# groundwork

A personal Claude Code and Codex skill kit for programming work — built to replace the `superpowers` plugin.

Six skills chained together, a second entry point (`pair-development`) for when you'd rather plan together, plus three standalone skills for when you need them.

[![groundwork: how it works](https://img.youtube.com/vi/abc123XYZ/maxresdefault.jpg)](https://youtu.be/YPFJvc5Wbc8)
## The chain

- `feature-development` — entry point. Figures out whether a request is new work or a continuation of something already in progress, then routes into the rest.
- `discovery` — clarifies an ambiguous request: confirms where to look for missing context, then reports back a plain-English mental model before any technical detail.
- `writing-plans` — turns an understood problem into a short plan (`plans/<timestamp>-<slug>.md`): overview, goal, assumptions, per-task goal/contract/approach/workflow, out of scope. Before the task list is final it checks boundaries: every reader and writer of what the plan changes, in every repo involved, plus copies, shared writers, shared storage, third-party limits and existing data in every store, recorded in an Impact section. The per-task approach records the technical mechanism chosen (sync vs async, REST vs gRPC, queue vs event emitter, what to reuse) so you can review it before any code exists.
- `writing-test-plan` — turns an approved plan into a plain-English test plan (`plans/<timestamp>-<slug>-test-plan.md`), one concrete step-by-step scenario per test case, including cases for the boundaries the plan names, and says which services run for real.
- `test-driven-development` — implements from the test plan: red → green → refactor, tests traceable to test-plan IDs, code placed in the right architectural layer (business vs infrastructure), with a checklist for concurrency/scale correctness (N+1, race conditions across every writer, atomicity and effects only after commit, consistency, idempotency, timeouts, unbounded queries, messy input, authorization), and rules for fakes that behave like the real thing. Before calling the work ready for a PR it checks a clean checkout installs and builds. It follows the plan's approach, and once the test plan is approved it keeps going task by task on its own.
- `verify-change` — runs after each task, in a fresh agent (a subagent, or a fresh session where the tool has none) that gets only the plan, the test plan, the task and the verification file path, never the diff or the implementer's reasoning. On a failure, `test-driven-development` fixes it and a new fresh agent verifies again. It independently carries out each test-plan case against the real running system through its real interface, and saves evidence per case (pass / fail / not verified, with what ran for real; a result that came from a stand-in is never a pass) to `plans/<timestamp>-<slug>-verification.md`, which is what you review instead of the diff. In Claude Code, each pass also cites the command log entry whose output shows it (see Enforcement).

`pair-development` is the other entry point: the same as `feature-development` (it resumes work already in `plans/`, then runs `test-driven-development` with an independent `verify-change` after every task and the clean-build check), but planning is `pair-planning` with you instead of `discovery` → `writing-plans` → `writing-test-plan`. Right after you approve the test plan it asks once whether to run `role-play-testing` as the final check, and if you say yes it runs it at the end and reports the verification file and the role-play report together.

## On demand

These aren't part of the main chain. Claude can start `pair-planning` and `role-play-testing` by itself when your request fits them (and `pair-development` runs both); `course-correct` only runs when you start it:

- `/groundwork:pair-planning` — an alternative to the `discovery` → `writing-plans` → `writing-test-plan` steps, for when you want to shape the plan yourself. You talk the problem through with Claude, then say what the tasks are, what each does and which test cases it needs. Claude acts as a peer: it gives its own view, drafts one piece when you're unsure, and writes each agreed piece straight into the plan and test plan files, without rewriting what you already agreed. It follows the same content rules as `writing-plans` and `writing-test-plan` (it refers to them rather than copying them) and produces the same two files, so you approve once and `test-driven-development` and `verify-change` take over.
- `/groundwork:course-correct` — for a small correction to work that already has a plan. Leaves the original plan and test plan untouched and writes a short correction plan and correction test plan that point back to them and cover only what changes. You approve the plan, then the test plan, and then implementation and verification run on their own, the same as `feature-development`.
- `/groundwork:role-play-testing` — picks the feature's user-facing flows from the plan and verification file (core flows first, flagging any never run end to end), plays the system's real actors through them against a running local or staging system with every service real, then writes a findings report that opens with a per-flow coverage table (`role-play-reports/<timestamp>-<slug>.md`). It reports only and never fixes anything.

## Enforcement (Claude Code only)

The skills are the rules, and on their own they're prose the model can skip. In Claude Code, the plugin also ships hooks (`plugins/groundwork/hooks/hooks.json`, loaded automatically). A `PreToolUse` hook holds the main gate in place: no code changes until **you** have approved the test plan. Codex doesn't load them, and the skills work the same without it.

It also keeps a command log, so a pass in the verification file is backed by real command output the model couldn't have written (see "Evidence" below).

**When it acts.** Only while a groundwork chain is running, shown by the marker file `plans/.groundwork-active` in your project:

```
plan: plans/2026-08-26-1430-add-payment-retry.md
test-plan: plans/2026-08-26-1430-add-payment-retry-test-plan.md
```

`feature-development`, `course-correct` and `pair-planning` write it once the plan is saved (or found, when picking up work), and `test-driven-development` deletes it after the last task is verified (or `pair-development` after `role-play-testing`, when that runs). No marker, no checks. Nothing is enforced before the plan file exists (during discovery and while the plan is being written).

**How you approve the test plan.** When you've reviewed it, run the approve script yourself, in the Claude Code prompt with the `!` prefix:

```
! bash "<plugin folder>/hooks/approve.sh" plans/2026-08-26-1430-add-payment-retry-test-plan.md
```

You don't need to find the plugin folder: the first time Claude is blocked, the block message prints the exact command with the absolute path, ready to copy. You can also run the same command (without `!`) in any terminal from the project folder. The script writes a `Status: approved` line into the test plan and records the sha256 of the test plan and the plan in `plans/.groundwork-approved`. Claude never runs it: a `!` command runs directly in your shell, not through Claude's tools.

**What is blocked while the marker exists** (the tool call is refused, and Claude is told to stop and ask you, not to find another way):

- Before approval: any edit or file write inside the project but outside `plans/`, through the file editing tools or through common Bash write patterns (`>`/`>>`, `tee`, `sed -i`, `perl -i`, `cp`/`mv`/`rm`/`touch`/`mkdir`, `dd of=`, `git checkout`/`restore`/`stash`/`reset --hard`/`apply`, `find -delete`, `xargs rm`, inline `python -c`/`node -e` code that writes files, writes inside `bash -c` or heredocs). Read-only commands and test runs are allowed, and so are writes outside the project (for example `/tmp`).
- Before approval: rewriting or deleting `plans/.groundwork-active`. Creating it is always allowed.
- Always: Claude approving on its own behalf, by adding a `Status: approved` line to a file in `plans/`, touching `plans/.groundwork-approved` in any way, or running `approve.sh`.
- After approval: any change to the approved test plan or plan. A change goes through `course-correct`, which writes new files.
- If either approved file changes some other way, its hash no longer matches, the approval is void, and code changes are blocked again until you re-approve.
- Always: writing, moving or deleting anything in `plans/.groundwork-log/` (the command log), and `git clean` (which can delete it). Reading it is fine.

**Evidence.** While the marker exists, a `PostToolUse` / `PostToolUseFailure` hook on Bash (`log.sh`) records every command Claude or a subagent runs, with its stdout, stderr and exit code (or the combined output of a failed command), the session and subagent ids, as `plans/.groundwork-log/<id>.json`. Each output field keeps at most 64,000 characters (the start and end, with a note of how much was cut; set `GROUNDWORK_LOG_CAP` to change it). After each command Claude is told the entry id, and `verify-change` cites it for each case as ``log: <id> `<excerpt copied from the output>` ``. A `Stop` and `SubagentStop` hook (`check-evidence.sh`) then checks the plan's verification file whenever Claude or a subagent finishes: every cited id must exist, its excerpt must appear in that entry's output, and every case marked pass must have such a citation. If not, it sends the list back and Claude fixes the citation, re-runs the case, or marks it not verified. It lets the stop through the second time in a row, so it can't loop.

**Limits.** The hook checks the process, not the quality of the plan or the code. The Bash check is a heuristic parser, not a sandbox: a determined workaround (an obscure command or interpreter, a file name built at runtime, a script stored outside the project and then run) can get past it, and the hash check on the approved files is only a backstop for those two files. The block message tells Claude not to try. The command log has the same limits, plus: once the test plan is approved Claude may delete the marker, and while it is gone nothing guards the log; the evidence check proves an excerpt came from a command's output, not that it was the right command for the case; and a result seen only in a browser has no log entry, so `verify-change` backs it with a command or marks it not verified. It needs `jq`; without it, every edit is blocked while a marker exists, and nothing is logged or checked. You may want to add `plans/.groundwork-active`, `plans/.groundwork-approved` and `plans/.groundwork-log/` to your project's `.gitignore`. To end a chain by hand, delete the marker yourself (`! rm plans/.groundwork-active`). Tests for the hooks: `bash plugins/groundwork/hooks/tests/run.sh`.

## Install on a new machine

### Claude Code

```bash
# one-time per machine
/plugin marketplace add git@github.com:phamtrungdungdhsp/groundwork.git
/plugin install groundwork@groundwork
```

### Codex

```bash
# one-time per machine
codex plugin marketplace add phamtrungdungdhsp/groundwork
```

Then open the Plugins directory in the Codex desktop app, choose the `groundwork` marketplace and install `groundwork`.

The skills are shared: both tools read the same `plugins/groundwork/skills/` folder. Keep skill text tool-neutral (don't name Claude-only tools such as `AskUserQuestion` or the `Skill` tool). `disable-model-invocation: true` in the frontmatter of `course-correct` is a Claude Code setting that Codex may ignore.

## Update after editing a skill

Push your changes to the git remote, then on each machine:

```bash
# Claude Code
/plugin marketplace update groundwork
/plugin update groundwork

# Codex
codex plugin marketplace upgrade
```

(exact update subcommands may vary by version — check `/plugin help` or `codex plugin marketplace --help` if these don't match)

## Repo layout

```
.claude-plugin/marketplace.json   <- Claude: lists the plugin below
.agents/plugins/marketplace.json  <- Codex: lists the plugin below
plugins/groundwork/
  .claude-plugin/plugin.json      <- Claude manifest
  plugin.json                     <- Codex manifest
  hooks/                          <- Claude Code only (see Enforcement)
    hooks.json                    <- hook config (PreToolUse, PostToolUse(Failure), Stop, SubagentStop)
    guard.sh                      <- the checks before a tool runs
    log.sh                        <- the command log
    check-evidence.sh             <- the evidence check on the verification file
    approve.sh                    <- run by you to approve a test plan
    lib.sh
    tests/run.sh
  skills/
    feature-development/SKILL.md
    discovery/SKILL.md
    writing-plans/SKILL.md
    writing-test-plan/SKILL.md
    test-driven-development/SKILL.md
    verify-change/SKILL.md
    pair-development/SKILL.md
    pair-planning/SKILL.md
    course-correct/SKILL.md
    role-play-testing/SKILL.md
```

To add a new skill to the kit later: create `plugins/groundwork/skills/<name>/SKILL.md`, bump the `version` in `plugins/groundwork/.claude-plugin/plugin.json`, `plugins/groundwork/plugin.json` and `.claude-plugin/marketplace.json` (keep all three equal), commit, push, and run the update commands above on each machine.
