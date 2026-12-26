# groundwork

A personal Claude Code and Codex skill kit for programming work — built to replace the `superpowers` plugin.

You are the PM and Claude is your assistant. You say what you need, approve the tasks and accept the result; Claude coordinates four agents (`ba`, `tech-lead`, `dev`, `tester`), decides the small things along the way, and reports what it decided.

[![groundwork: how it works](https://img.youtube.com/vi/abc123XYZ/maxresdefault.jpg)](https://youtu.be/YPFJvc5Wbc8)
## How it works

In Claude Code the plugin is on in every session, in every project: a `SessionStart` hook tells Claude its role and which agent to call for what (set `GROUNDWORK_PM=0` to turn it off). You just open a session and type.

| You ask about | Claude calls |
|---------------|--------------|
| Something to build or change | nobody yet: Claude makes the requirement clear with you first |
| How something works today, what is missing | `ba` |
| Whether it is feasible, and the solution | `ba` and `tech-lead`, once you confirm the requirement |
| A plan and test plan | nobody: Claude writes them, after agents have read the code |
| Code | `dev` (test-driven) |
| Testing | `tester` (evidence required) |
| A simple question, a trivial change | nobody: Claude answers or does it |

For real work, `pm-assistant` runs the flow:

1. **The requirement first, then the code.** Like a PM with a client: for something to build or change, Claude first makes the requirement clear with you (what it understood, its own view, only the questions that change what gets built) and reads no code yet; it asks `ba` only when the discussion depends on one fact about the current system. Once you confirm the requirement, `ba` and `tech-lead` read the code to say whether it is feasible and how to build it. A question about the system as it is goes to `ba` right away. Nothing Claude tells you about the existing system is a guess: each fact comes with `file:line`, and what nobody read is labelled "not checked".
2. **The task list, then one card at a time.** First a short list: each task, what it does and the problem it solves. You approve the list, then Claude sends one task per message as a short card: Scenario, Database change, Solution (per mechanism: what it uses, on which data, when it runs and how it fails, what was rejected), Decisions / Rules, the code facts it stands on, and its test cases at one line each. You approve, or change the card.
3. **The two files.** Claude writes the full plan (`plans/<timestamp>-<slug>.md`) and test plan (`-test-plan.md`), which only spell out the cards. No second approval; they are there for the agents and for you to review later.
4. **Build and verify.** `dev` builds each task test first; a fresh `tester` then checks every case on the real running system and saves evidence to `-verification.md`. Bugs and missing cases are Claude's to decide; it asks you only on a real 50/50 or when it would change something you approved.
5. **Report.** `-report.md`: the result per task, every decision Claude made for you, bugs fixed, what changed in the test plan, and what you should look at.

## Agents

In `plugins/groundwork/agents/`. They report to Claude, never to you.

- `ba` — read-only. How it works today, in plain language, with `file:line`, plus everything else that reads or writes the same data.
- `tech-lead` — read-only. Options with one recommendation, what the change reaches, and how it fails: a lost response between services, data loss, a duplicate call, a half-done action.
- `dev` — follows `test-driven-development`. Never edits the plan or the test plan.
- `tester` — follows `verify-change` (or `role-play-testing`). Gets only the plan, the test plan and the verification file path, never the diff. No evidence, no pass.

## Skills

- `pm-assistant` — the entry point: the flow above.
- `writing-plans` — how the plan file is written: overview, goal, database changes, an Impact section (every other reader and writer of what changes, copies, existing data, third-party limits), and per task a scenario, placement, contract, decisions and rules, workflow. Its "Failures to raise" lists what a plan must not leave silent: a lost response between services, data loss, duplicate calls, races, half-done actions.
- `writing-test-plan` — how the test plan file is written: one step-by-step scenario per case, how to run and observe the real system, the cases that come from the decisions and boundaries, and every existing test whose expected result changes (old and new workflow).
- `test-driven-development` — the build: one test per test-plan case, red, green, refactor, code placed in the right layer, a checklist for the bugs that only show under real traffic (lost response and data loss, races, atomicity, consistency, idempotency, timeouts, N+1, unbounded queries, messy input, authorization), and a clean-checkout build before a pull request.
- `verify-change` — the verification: a fresh agent that didn't write the code carries out every test-plan case through the real interface and records pass / fail / not verified with evidence; a result that came from a stand-in is never a pass.
- `course-correct` — a small correction to work that already has a plan: a correction list and then one card at a time, then a correction plan and test plan that point back to the originals, which stay untouched.
- `role-play-testing` — a `tester` plays the system's real actors through its user-facing flows against a running local or staging system and writes a findings report (`role-play-reports/<timestamp>-<slug>.md`). Reports only.
- `backend-clean-architecture` — the layer rules for backend code (`common / controllers / application / shared / infrastructure`, application modules by business domain, API groups in controllers that may call several modules, guards and middleware in `infrastructure/http`, ports for outside dependencies, no cycles between sibling folders), with references for Rust + Axum + SQLx and NestJS + TypeORM. Plans use it for each task's **Placement**, and `dev` places code by it and runs the project's layer check after each task. A project's own `ARCHITECTURE.md` or layer check wins where it differs.
- `/groundwork:backend-scaffold` — creates the base of a new backend service (Rust + Axum + SQLx or NestJS + TypeORM) from fixed templates with `scaffold.sh`: the five layers, a `health` API group, database pool and migrations, strict lint, CI, `ARCHITECTURE.md`, `.groundwork/layers` and `scripts/check-layers.sh`, then proves it builds and that the layer check catches planted violations. Pointed at an existing project, it audits it instead (`scaffold.sh --audit`) and records what you choose to keep as a temporary `exception=`.

**Codex.** The skills are shared, but the session hook and the agents are Claude Code only: Codex doesn't coordinate. There, load `pm-assistant` yourself and it plays each role in turn, with the verification in a fresh session.

## Enforcement (Claude Code only)

The skills are the rules, and on their own they're prose the model can skip. In Claude Code, the plugin also ships hooks (`plugins/groundwork/hooks/hooks.json`, loaded automatically) that put Claude in the assistant role at the start of every session and back the verification file with real command output the model couldn't have written. Codex doesn't load them. Approving the task cards stays in the conversation: you say yes in chat.

**Session start.** A `SessionStart` hook (`session-start.sh`) prints the role and the rules for which agent to call, on startup, resume, clear and compact, so the role survives a compacted conversation. It is a few lines; the details are in `pm-assistant`, loaded only when there is real work. `GROUNDWORK_PM=0` turns it off.

**When it acts.** Logging and the evidence check run only while a groundwork chain is running, shown by the marker file `plans/.groundwork-active` in your project:

```
plan: plans/2026-08-26-1430-add-payment-retry.md
test-plan: plans/2026-08-26-1430-add-payment-retry-test-plan.md
```

`pm-assistant` and `course-correct` write it once the plan is saved (or found, when picking up work) and delete it after the report. It only says "a chain is running: log commands and check evidence"; it gates nothing. No marker, no logging and no check.

**Command log.** While the marker exists, a `PostToolUse` / `PostToolUseFailure` hook on Bash (`log.sh`) records every command Claude or a subagent runs, with its stdout, stderr and exit code (or the combined output of a failed command), the session and subagent ids, as `plans/.groundwork-log/<id>.json`. Each output field keeps at most 64,000 characters (the start and end, with a note of how much was cut; set `GROUNDWORK_LOG_CAP` to change it). After each command Claude is told the entry id, and `verify-change` cites it for each case as ``log: <id> `<excerpt copied from the output>` ``.

**Evidence check.** A `Stop` and `SubagentStop` hook (`check-evidence.sh`) checks the plan's verification file whenever Claude or a subagent finishes: every cited id must exist, its excerpt must appear in that entry's output, and every case marked pass must have such a citation. If not, it sends the list back and Claude fixes the citation, re-runs the case, or marks it not verified. It lets the stop through the second time in a row, so it can't loop.

**Log protection.** A `PreToolUse` hook (`guard.sh`) refuses any tool call that writes, moves or deletes something in `plans/.groundwork-log/`, or deletes or replaces a folder holding it: the file editing tools, and common Bash patterns (`>`/`>>`, `tee`, `sed -i`, `perl -i`, `cp`/`mv`/`rm`, `find -delete`, `rm -rf plans`, `git checkout`/`git restore` of a path inside the log, `git clean` and `git stash -u` when a log exists, inline `python -c`/`node -e` code with a line that names the log and writes, `xargs` that names the log, writes inside `bash -c` or heredocs). Reading the log is fine, including a script that reads the log and writes another file such as the verification file. It acts whether or not the marker exists, so removing the marker doesn't open the log to edits. When it blocks, Claude is told to split the command if it only meant to read the log, and otherwise to stop and tell you; it doesn't wait for your answer just because a read was caught. Nothing else is blocked.

**Role limits.** A `PreToolUse` hook (`roles.sh`) turns the rules the agents are given into blocks. It knows which agent is calling from the hook input.

- `ba` and `tech-lead` are read-only: no file tool, and Bash runs only an allow list of read-only commands (`cat`, `grep`, `rg`, `find`, `sed` without `-i`, `git log` / `show` / `diff` / `blame`, ...), plus the read-only forms of four tools: `npm ls` / `view` / `why`, `docker ps` / `logs` / `inspect` (and `docker compose ps` / `logs` / `config`), `psql -c` with a plain query (no `INSERT` / `UPDATE` / `DELETE` / DDL, no `-f`, no `\copy`), and `curl` with GET or HEAD (no body, no upload, no file saved outside a temp folder). Anything else, a redirection into a file included, is refused.
- No agent changes the plan or the test plan named in the marker, through a file tool or Bash. Only the main session does.
- The `tester` changes no code: its file tools write only under `plans/`, `role-play-reports/` or a temp folder, and its Bash commands can't change a git-tracked file or rewrite the working tree (`git checkout -- path`, `reset --hard`, `stash`). Untracked files (a `.env`, build output, logs) are fine, so it can still start the system.
- At most four `tester` runs per plan (the first verification and three fix rounds; `GROUNDWORK_MAX_VERIFY` changes it). The fifth is refused with a message to stop and report to you. The count is kept in `plans/.groundwork-log/.tester-runs`, which the log protection keeps the model from resetting; delete it yourself to allow more. A role-play run isn't counted.
- `dev` stops after 150 turns (`maxTurns` in `agents/dev.md`).
- `plans/.groundwork-active` can't be deleted before the plan's `-report.md` exists. If you want to abandon the work, delete it yourself.

**Windows.** Claude Code on Windows gives the hooks drive paths (`D:\proj\plans\a.md`); they are read as Git Bash writes them (`/d/proj/plans/a.md`), the temp folder is recognised by its drive path too, and line endings from `jq` are stripped. `.gitattributes` keeps every `.sh` file on LF. Not handled: folder names that differ only in case, and `\\server\share` paths. The hook tests run on Ubuntu and Windows in GitHub Actions (`.github/workflows/groundwork-tests.yml`); the cases that need a real drive path run only there.

**When the hooks can't work.** The session start prints a warning when `jq` is missing, and when `plans/.groundwork-active` exists in the session's folder but the hooks can't find that project from the folder they are given, so a run without a log is noticed before it starts.

**Code map.** `code-map.sh` writes `.groundwork/code-map.md`: every file of the project's application layer, its functions with line numbers (Rust, TypeScript and Go; other files are listed without functions; test files are left out) and what each file imports from the rest of the project. Agents open it first to find the module, then read the code, instead of searching the whole tree on every call. It runs at the start of every session and each time an agent finishes, so it follows the code. The application folder is `<src>/application` from `.groundwork/layers`; a project without that file gets `.groundwork/code-map.conf` with `app=<folder>` (Claude proposes the folder once and you confirm; `app=none` means no map). Run it by hand with `bash plugins/groundwork/hooks/code-map.sh <project folder>`. Commit the `.conf`, not the map: add `.groundwork/code-map.md` to `.gitignore`. `GROUNDWORK_CODE_MAP=0` turns it off. The map is found by pattern, not by a parser, so a function written in an unusual way can be missing; it tells agents where to look and is never evidence.

`GROUNDWORK_ROLE_LIMITS=0` turns the hook off. What stays an instruction, because no hook can check it: reading the code before writing a card, no code before you approve, not handing the tester the diff, and never running against production.

**Permissions.** Another `PreToolUse` hook (`permissions.sh`) saves permission prompts for routine steps and guards the shared branches. It lets these run without asking: `git add`, `commit`, `status`, `diff`, `log`, `show`, `fetch`, a `git push` to any branch that isn't protected, `gh pr create` / `view` / `list` / `status` / `checks` / `diff`, and reading files in a temp folder (`/tmp`, `/var/tmp`, `$TMPDIR`) with Read, Grep, Glob, `cat`, `grep`, `head`, `tail` and the like. A command is allowed only when every part of it (across `&&`, `;`, `|`) is on that list, with no redirection to a file and no command substitution other than the usual `"$(cat <<'EOF' ... EOF)"` commit message; anything else gets the normal prompt. It always blocks a push to a protected branch (`main`, `dev` and `staging`, or the space-separated list in `GROUNDWORK_PROTECTED_BRANCHES`), including `git push` with no branch while on one, `HEAD:main`, `:main`, `--all` and `--mirror`, so changes reach those branches through a pull request. `gh pr merge` is not allowed automatically. Set `GROUNDWORK_AUTO_ALLOW=0` to keep the push block and turn the allowing off.

**Layer check.** A `PostToolUse` hook on Edit / Write / MultiEdit (`layers.sh`) runs the layer check after every edit of a file in the source folder of a project that has `.groundwork/layers` (projects made by `backend-scaffold` have one; add it by hand to an existing project to opt in). It runs the project's own `scripts/check-layers.sh` when there is one, otherwise the plugin's copy (`skills/backend-scaffold/scripts/check-layers.sh`), over the whole source folder. When the check fails, Claude is shown each violation (file, line, rule) and told to move the code to the right layer, not to loosen the check. Besides the layer direction it reports a cycle between sibling folders (`infrastructure/mail` and `infrastructure/database` using each other) with the import behind each step; paths listed as `exception=` are reported apart and don't fail it. With no `.groundwork/layers`, or for a file outside the source folder, it does nothing.

**Limits.** The hooks check the evidence, not the quality of the plan or the code, and not that the plan was approved (that is up to you in the conversation). The Bash checks (the log protection and the role limits) are a heuristic parser, not a sandbox: a determined workaround (an obscure command or interpreter, a file name built at runtime, a script stored elsewhere that writes the log) can get past it; the block message tells Claude never to change the log. The evidence check proves an excerpt came from a command's output, not that it was the right command for the case; and a result seen only in a browser has no log entry, so `verify-change` backs it with a command or marks it not verified. Everything needs `jq`; without it nothing is logged or checked, and the guard only refuses tool calls that name the log. You may want to add `plans/.groundwork-active` and `plans/.groundwork-log/` to your project's `.gitignore`. To end a chain by hand, delete the marker (`rm plans/.groundwork-active`). Tests for the hooks: `bash plugins/groundwork/hooks/tests/run.sh`. Tests for the skill texts, the layer check and the scaffold: `bash plugins/groundwork/tests/docs.sh`, `bash plugins/groundwork/tests/check-layers.sh`, `bash plugins/groundwork/tests/scaffold.sh` (slow: builds a Rust and a NestJS project).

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

The skills are shared: both tools read the same `plugins/groundwork/skills/` folder. Keep skill text tool-neutral (don't name Claude-only tools such as `AskUserQuestion` or the `Skill` tool).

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
    hooks.json                    <- hook config (SessionStart, PreToolUse, PostToolUse(Failure), Stop, SubagentStop)
    session-start.sh              <- the assistant role and the agent rules, every session
    guard.sh                      <- protects the command log
    roles.sh                      <- keeps each agent to its role, limits verification rounds
    analyze.sh                    <- the Bash command parser guard.sh and roles.sh share
    permissions.sh                <- allows routine git/gh/temp reads, blocks pushes to main/dev/staging
    log.sh                        <- the command log
    check-evidence.sh             <- the evidence check on the verification file
    layers.sh                     <- the layer check after each edit (projects with .groundwork/layers)
    lib.sh
    tests/run.sh
  tests/                          <- docs.sh, check-layers.sh, scaffold.sh
  agents/                         <- Claude Code only: ba.md, tech-lead.md, dev.md, tester.md
  skills/
    pm-assistant/SKILL.md         <- the entry point
    writing-plans/SKILL.md
    writing-test-plan/SKILL.md
    test-driven-development/SKILL.md
    verify-change/SKILL.md
    course-correct/SKILL.md
    role-play-testing/SKILL.md
    backend-clean-architecture/   <- SKILL.md + references/ (rust-axum-sqlx, nestjs-typeorm)
    backend-scaffold/             <- SKILL.md, scripts/ (scaffold.sh, check-layers.sh, test-check-layers.sh), templates/
```

To add a new skill to the kit later: create `plugins/groundwork/skills/<name>/SKILL.md`, bump the `version` in `plugins/groundwork/.claude-plugin/plugin.json`, `plugins/groundwork/plugin.json` and `.claude-plugin/marketplace.json` (keep all three equal), commit, push, and run the update commands above on each machine.
