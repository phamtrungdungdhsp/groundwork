# groundwork

A personal Claude Code and Codex skill kit for programming work — built to replace the `superpowers` plugin.

Six skills chained together, a second entry point (`pair-development`) for when you'd rather plan together, three standalone skills for when you need them, and two for backend work: the layer rules (`backend-clean-architecture`) and a scaffold for new services (`backend-scaffold`).

[![groundwork: how it works](https://img.youtube.com/vi/abc123XYZ/maxresdefault.jpg)](https://youtu.be/YPFJvc5Wbc8)
## The chain

- `feature-development` — entry point. Figures out whether a request is new work or a continuation of something already in progress, then routes into the rest.
- `discovery` — clarifies an ambiguous request: confirms where to look for missing context, then reports back a plain-English mental model before any technical detail.
- `writing-plans` — turns an understood problem into a short plan (`plans/<timestamp>-<slug>.md`): overview, goal, assumptions, per-task goal/contract/approach/workflow, out of scope. Before the task list is final it checks boundaries: every reader and writer of what the plan changes, in every repo involved, plus copies, shared writers, shared storage, third-party limits and existing data in every store, recorded in an Impact section. The per-task approach records the technical mechanism chosen (sync vs async, REST vs gRPC, queue vs event emitter, what to reuse) so you can review it before any code exists.
- `writing-test-plan` — turns an approved plan into a plain-English test plan (`plans/<timestamp>-<slug>-test-plan.md`), one concrete step-by-step scenario per test case, including cases for the boundaries the plan names, and says which services run for real. When a task changes existing logic, it lists every existing test that has to change, with its old workflow and its new workflow, so a changed expectation is reviewed before code exists instead of edited in silently.
- `test-driven-development` — implements from the test plan: red → green → refactor, tests traceable to test-plan IDs, code placed in the right architectural layer (business vs infrastructure), with a checklist for concurrency/scale correctness (N+1, race conditions across every writer, atomicity and effects only after commit, consistency, idempotency, timeouts, unbounded queries, messy input, authorization), and rules for fakes that behave like the real thing. Before calling the work ready for a PR it checks a clean checkout installs and builds. It follows the plan's approach, and once the test plan is approved it keeps going task by task on its own.
- `verify-change` — runs once, when every task in the plan is implemented, in a fresh agent (a subagent, or a fresh session where the tool has none) that gets only the plan, the test plan and the verification file path, starts the real system once and checks every task's cases against it, never the diff or the implementer's reasoning. On a failure, `test-driven-development` fixes it and a new fresh agent verifies again. It independently carries out each test-plan case against the real running system through its real interface, and saves evidence per case (pass / fail / not verified, with what ran for real; a result that came from a stand-in is never a pass) to `plans/<timestamp>-<slug>-verification.md`, which is what you review instead of the diff. In Claude Code, each pass also cites the command log entry whose output shows it (see Enforcement).

`pair-development` is the other entry point: the same as `feature-development` (it resumes work already in `plans/`, then runs `test-driven-development` then an independent `verify-change` once at the end and the clean-build check), but planning is `pair-planning` with you instead of `discovery` → `writing-plans` → `writing-test-plan`. Right after you approve the test plan it asks once whether to run `role-play-testing` as the final check, and if you say yes it runs it at the end and reports the verification file and the role-play report together.

## On demand

These aren't part of the main chain. Claude can start `pair-planning` and `role-play-testing` by itself when your request fits them (and `pair-development` runs both); `course-correct` only runs when you start it:

- `/groundwork:pair-planning` — an alternative to the `discovery` → `writing-plans` → `writing-test-plan` steps, for when you want to shape the plan yourself. You talk the problem through with Claude, then say what the tasks are, what each does and which test cases it needs. Claude acts as a peer: it gives its own view, drafts one piece when you're unsure, and writes each agreed piece straight into the plan and test plan files, without rewriting what you already agreed. It follows the same content rules as `writing-plans` and `writing-test-plan` (it refers to them rather than copying them) and produces the same two files, so you approve once and `test-driven-development` and `verify-change` take over.
- `/groundwork:course-correct` — for a small correction to work that already has a plan. Leaves the original plan and test plan untouched and writes a short correction plan and correction test plan that point back to them and cover only what changes. You approve the plan, then the test plan, and then implementation and verification run on their own, the same as `feature-development`.
- `backend-clean-architecture` — the layer rules for backend code (`common / controllers / application / shared / infrastructure`, application modules by business domain, API groups in controllers that may call several modules, guards and middleware in `infrastructure/http`, ports for outside dependencies, no cycles between sibling folders), general rules first and then how each stack lays them out, with references for Rust + Axum + SQLx and NestJS + TypeORM (where the controller lives in the domain's folder). `writing-plans` and `pair-planning` use it for each task's **Placement** (module, layer, port, route), and `test-driven-development` places code by it and runs the project's layer check after each task. A project's own `ARCHITECTURE.md` or layer check wins where it differs.
- `/groundwork:backend-scaffold` — creates the base of a new backend service (Rust + Axum + SQLx or NestJS + TypeORM) from fixed templates with `scaffold.sh`, not by writing files freehand: the five layers with no business module yet, a `health` API group, `infrastructure/http` for guards and middleware, database pool and migrations, strict lint, `Makefile`, CI, `ARCHITECTURE.md`, `CLAUDE.md`, `.groundwork/layers` and `scripts/check-layers.sh`. Before reporting done it builds, tests, runs the layer check and a negative test that plants forbidden imports and expects the check to catch each one. You add modules later, through the chain. Pointed at a project that already exists, it audits it instead (`scaffold.sh --audit`), suggests each change, and records what you choose to keep as a temporary `exception=` in `.groundwork/layers`.
- `/groundwork:role-play-testing` — picks the feature's user-facing flows from the plan and verification file (core flows first, flagging any never run end to end), plays the system's real actors through them against a running local or staging system with every service real, then writes a findings report that opens with a per-flow coverage table (`role-play-reports/<timestamp>-<slug>.md`). It reports only and never fixes anything.

## Enforcement (Claude Code only)

The skills are the rules, and on their own they're prose the model can skip. In Claude Code, the plugin also ships hooks (`plugins/groundwork/hooks/hooks.json`, loaded automatically) that back the verification file with real command output the model couldn't have written. Codex doesn't load them, and the skills work the same without them. Approving the plan and the test plan stays in the conversation: you say yes in chat.

**When it acts.** Logging and the evidence check run only while a groundwork chain is running, shown by the marker file `plans/.groundwork-active` in your project:

```
plan: plans/2026-08-26-1430-add-payment-retry.md
test-plan: plans/2026-08-26-1430-add-payment-retry-test-plan.md
```

`feature-development`, `course-correct` and `pair-planning` write it once the plan is saved (or found, when picking up work), and `test-driven-development` deletes it after the last task is verified (or `pair-development` after `role-play-testing`, when that runs). It only says "a chain is running: log commands and check evidence"; it gates nothing. No marker, no logging and no check.

**Command log.** While the marker exists, a `PostToolUse` / `PostToolUseFailure` hook on Bash (`log.sh`) records every command Claude or a subagent runs, with its stdout, stderr and exit code (or the combined output of a failed command), the session and subagent ids, as `plans/.groundwork-log/<id>.json`. Each output field keeps at most 64,000 characters (the start and end, with a note of how much was cut; set `GROUNDWORK_LOG_CAP` to change it). After each command Claude is told the entry id, and `verify-change` cites it for each case as ``log: <id> `<excerpt copied from the output>` ``.

**Evidence check.** A `Stop` and `SubagentStop` hook (`check-evidence.sh`) checks the plan's verification file whenever Claude or a subagent finishes: every cited id must exist, its excerpt must appear in that entry's output, and every case marked pass must have such a citation. If not, it sends the list back and Claude fixes the citation, re-runs the case, or marks it not verified. It lets the stop through the second time in a row, so it can't loop.

**Log protection.** A `PreToolUse` hook (`guard.sh`) refuses any tool call that writes, moves or deletes something in `plans/.groundwork-log/`, or deletes or replaces a folder holding it: the file editing tools, and common Bash patterns (`>`/`>>`, `tee`, `sed -i`, `perl -i`, `cp`/`mv`/`rm`, `find -delete`, `rm -rf plans`, `git checkout`/`git restore` of a path inside the log, `git clean` and `git stash -u` when a log exists, inline `python -c`/`node -e` code with a line that names the log and writes, `xargs` that names the log, writes inside `bash -c` or heredocs). Reading the log is fine, including a script that reads the log and writes another file such as the verification file. It acts whether or not the marker exists, so removing the marker doesn't open the log to edits. When it blocks, Claude is told to split the command if it only meant to read the log, and otherwise to stop and tell you; it doesn't wait for your answer just because a read was caught. Nothing else is blocked.

**Permissions.** A second `PreToolUse` hook (`permissions.sh`) saves permission prompts for routine steps and guards the shared branches. It lets these run without asking: `git add`, `commit`, `status`, `diff`, `log`, `show`, `fetch`, a `git push` to any branch that isn't protected, `gh pr create` / `view` / `list` / `status` / `checks` / `diff`, and reading files in a temp folder (`/tmp`, `/var/tmp`, `$TMPDIR`) with Read, Grep, Glob, `cat`, `grep`, `head`, `tail` and the like. A command is allowed only when every part of it (across `&&`, `;`, `|`) is on that list, with no redirection to a file and no command substitution other than the usual `"$(cat <<'EOF' ... EOF)"` commit message; anything else gets the normal prompt. It always blocks a push to a protected branch (`main`, `dev` and `staging`, or the space-separated list in `GROUNDWORK_PROTECTED_BRANCHES`), including `git push` with no branch while on one, `HEAD:main`, `:main`, `--all` and `--mirror`, so changes reach those branches through a pull request. `gh pr merge` is not allowed automatically. Set `GROUNDWORK_AUTO_ALLOW=0` to keep the push block and turn the allowing off.

**Layer check.** A `PostToolUse` hook on Edit / Write / MultiEdit (`layers.sh`) runs the layer check after every edit of a file in the source folder of a project that has `.groundwork/layers` (projects made by `backend-scaffold` have one; add it by hand to an existing project to opt in). It runs the project's own `scripts/check-layers.sh` when there is one, otherwise the plugin's copy (`skills/backend-scaffold/scripts/check-layers.sh`), over the whole source folder. When the check fails, Claude is shown each violation (file, line, rule) and told to move the code to the right layer, not to loosen the check. Besides the layer direction it reports a cycle between sibling folders (`infrastructure/mail` and `infrastructure/database` using each other) with the import behind each step; paths listed as `exception=` are reported apart and don't fail it. With no `.groundwork/layers`, or for a file outside the source folder, it does nothing.

**Limits.** The hooks check the evidence, not the quality of the plan or the code, and not that the plan was approved (that is up to you in the conversation). The Bash check is a heuristic parser, not a sandbox: a determined workaround (an obscure command or interpreter, a file name built at runtime, a script stored elsewhere that writes the log) can get past it; the block message tells Claude never to change the log. The evidence check proves an excerpt came from a command's output, not that it was the right command for the case; and a result seen only in a browser has no log entry, so `verify-change` backs it with a command or marks it not verified. Everything needs `jq`; without it nothing is logged or checked, and the guard only refuses tool calls that name the log. You may want to add `plans/.groundwork-active` and `plans/.groundwork-log/` to your project's `.gitignore`. To end a chain by hand, delete the marker (`rm plans/.groundwork-active`). Tests for the hooks: `bash plugins/groundwork/hooks/tests/run.sh`. Tests for the skill texts, the layer check and the scaffold: `bash plugins/groundwork/tests/docs.sh`, `bash plugins/groundwork/tests/check-layers.sh`, `bash plugins/groundwork/tests/scaffold.sh` (slow: builds a Rust and a NestJS project).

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

### Replacing a separately installed `backend-clean-architecture`

From 0.12.0 the plugin ships `backend-clean-architecture`. If you installed it on its own before, remove that copy so the two don't compete:

```bash
rm -rf ~/.claude/skills/backend-clean-architecture
```

A copy synced from claude.ai (under `~/.claude/skills/synced/`) is removed from the claude.ai skill settings instead.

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
    guard.sh                      <- protects the command log
    permissions.sh                <- allows routine git/gh/temp reads, blocks pushes to main/dev/staging
    log.sh                        <- the command log
    check-evidence.sh             <- the evidence check on the verification file
    layers.sh                     <- the layer check after each edit (projects with .groundwork/layers)
    lib.sh
    tests/run.sh
  tests/                          <- docs.sh, check-layers.sh, scaffold.sh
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
    backend-clean-architecture/   <- SKILL.md + references/ (rust-axum-sqlx, nestjs-typeorm)
    backend-scaffold/             <- SKILL.md, scripts/ (scaffold.sh, check-layers.sh, test-check-layers.sh), templates/
```

To add a new skill to the kit later: create `plugins/groundwork/skills/<name>/SKILL.md`, bump the `version` in `plugins/groundwork/.claude-plugin/plugin.json`, `plugins/groundwork/plugin.json` and `.claude-plugin/marketplace.json` (keep all three equal), commit, push, and run the update commands above on each machine.
