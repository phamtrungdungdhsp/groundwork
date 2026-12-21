---
name: backend-scaffold
description: Create the base of a new backend service (Rust + Axum + SQLx, or NestJS + TypeORM) that follows the backend-clean-architecture layers, from a fixed template with scaffold.sh, then prove it builds, its tests pass and its layer check catches violations. When the folder already holds a project, audit it against that layout instead, suggest each change, and record what the user keeps as a temporary exception. Use when the user wants to start a new backend project or service ('scaffold a new service', 'set up a new Rust/NestJS backend', 'create the codebase for a new project') or bring an existing one under the layer check. Not for adding a module, use case or port to an existing service: that goes through the groundwork chain with backend-clean-architecture.
---

# Backend Scaffold

## What this is for

A skeleton written from memory drifts: a layer goes missing, a route reaches the database directly, a
lint is forgotten, and every later change builds on that. Here the skeleton comes from fixed template
files and a script; you only choose the parameters. Never write the skeleton files by hand, and don't
"improve" the template in the generated project while scaffolding: if the template is wrong, say so.

The base has the five layers of `backend-clean-architecture` and no business module yet: a `health`
API group (NestJS: `application/health/`), `infrastructure/http/` for guards and middleware, the
database pool and migrations, strict lint, `Makefile`, CI, `ARCHITECTURE.md`,
`CLAUDE.md`, `.groundwork/layers`, `scripts/check-layers.sh` and `scripts/test-check-layers.sh`
(a negative test that plants forbidden imports and expects the check to catch each one). The user
adds business modules later, as they build features.

## Step 0 — When the folder already holds a project

If the target folder isn't empty and holds a project (a `Cargo.toml`, a `package.json`, a `src/`),
don't generate anything into it. Audit it instead with `scaffold.sh --audit`:

```bash
bash "<this skill's folder>/scripts/scaffold.sh" --audit --dir <dir>
```

It guesses the stack (pass `--stack` if it can't), writes nothing, and prints one `mismatch:` line
per difference with a suggestion: a missing `.groundwork/layers`, missing folders, folders in an old
layout, and what the layer check finds. Then:

1. Suggest each mismatch to the user in plain words, one by one or grouped when they are alike, with
   what the change would be ("move `src/controllers/routes/` to `controllers/<group>/routes/`").
2. For each one the user agrees to, the change is ordinary work: it goes through the groundwork chain
   (`feature-development`), not into this skill. Creating a missing `.groundwork/layers` is the
   exception: write it now, with the values the audit printed, since nothing can be checked without it.
3. For each one the user doesn't want to change, respect that: add a line
   `exception=<path inside src>` to `.groundwork/layers` with a comment saying why and the date
   (`exception=controllers/routes  # kept by the team, 2026-12-21`). Only what the user chose to keep
   becomes an exception, never something they didn't answer. Tell the user which lines you wrote.
   The check then lists those paths apart without failing, and `backend-clean-architecture` treats
   them as temporary exceptions of this project.
4. Run the audit again and report what is left.

## Step 1 — Ask for three things

Ask in one short message, with a default for each:

- **Stack:** `rust-axum-sqlx` or `nestjs-typeorm`. If the user named a language, that settles it.
- **Name:** kebab-case (`billing`, `billing-api`). It becomes the crate or package name.
- **Dir:** where to create it (default: `./<name>`). It must not exist or must be empty; if it holds
  a project, go to Step 0.

Don't ask for business modules, entities, ports or routes: the base has none, and they are added
later through `feature-development` or `pair-development`, placed by `backend-clean-architecture`.

## Step 2 — Run the script

```bash
bash "<this skill's folder>/scripts/scaffold.sh" --stack <stack> --name <name> --dir <dir>
```

It copies the template, fills in the name, adds the layer check scripts, then runs the self-check:

- Rust: `cargo build`, `cargo test`, `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`
- NestJS: `npm install`, `npm run build`, `npm test`, `npm run lint`
- both: `scripts/check-layers.sh` and `scripts/test-check-layers.sh`

It needs the stack's toolchain (Rust stable with cargo, or Node 22+ with npm) and network access to
download dependencies. It refuses a wrong stack, a name that isn't kebab-case and a non-empty folder
without writing anything. On a non-empty folder it stops: that is Step 0's case.

## Step 3 — Report

Report each check with its result (the script prints one `ok` or `FAIL` line per check). If one
failed, show its output, say the project was created but isn't verified, and stop: don't patch the
generated files to get past it, since the fault is in the template or the environment. Then tell the
user in a few lines:

- how to run it (`README.md` in the project) and that `GET /health` answers without a database
  when `RUN_MIGRATIONS=false`;
- that `make lint` (Rust) or `npm run lint:layers` (NestJS) and CI run the layer check, and in Claude
  Code the groundwork hook runs it after every edit in `src/`;
- to add each vendor they integrate to `vendors=` in `.groundwork/layers`;
- that the project isn't a git repository yet (`git init` when they want one).

## After scaffolding

Features go through the groundwork chain as usual. Each backend task in the plan names its
Placement, `test-driven-development` places code by `backend-clean-architecture` and its stack
reference, and the layer check must pass before a task is done.
