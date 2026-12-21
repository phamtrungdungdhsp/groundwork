---
name: backend-clean-architecture
description: >
  Enforce and apply a layered Clean Architecture (common / controllers / application / shared /
  infrastructure) across backend projects, with application modules bounded by business domain.
  Use this skill whenever the user asks to: create a new module, route, usecase, repository,
  service, background job or provider; review whether code is in the right layer or module; ask
  where to put logic; generate boilerplate files; or refactor code that violates layer or module
  boundaries. Trigger for any mention of "usecase", "repository", "route", "handler", "controller",
  "service layer", "which layer", "which module", "new module", "port", "provider", or "clean
  architecture" in a backend context. When in doubt, use this skill.
---

# Backend Clean Architecture Skill

## Overview

This skill enforces one consistent layered architecture across all backend projects.
The same structural rules apply regardless of language or framework.
Language-specific conventions are in the `references/` folder.

When helping the user:
1. Apply **Part 1** (common rules) always
2. Load the relevant **Part 2** reference file for the language/framework in use
3. If the project documents its own layer rules (README, ARCHITECTURE.md, a layer-check script), they win over this skill where they differ; say so when they do
4. If no reference file exists yet, apply Part 1 only and note that a language-specific reference could be added

---

## Part 1 — Universal Architecture Rules

### Layer Map

```
controllers/ → application/ → shared/ → infrastructure/ → common/
                     └──────────────────────────────────→ common/ (ports, errors, config)
```

| Layer | Role | Owns |
|---|---|---|
| `common/` | Shared foundation | Config, app state, app-wide errors, constants, clock, **ports** (traits infrastructure implements) |
| `controllers/` | Entry points | `routes/` (HTTP handlers), `dto/` (request/response shapes), `guards/` (auth, caller allowlists), `middleware/` |
| `application/` | Business logic | Use cases, grouped into one module per business domain |
| `shared/` | Shared business logic | Rules or view types that several application modules need (e.g. a permission check) |
| `infrastructure/` | Technical tools | DB repositories and models, external services, drivers, protocol byte mechanics, provider factories |

### Modules: one business domain each

An `application/` module is **one business domain, and the domain is its boundary**. It holds every use case about that domain.

- `member/` — everything about managing people in an organization: invite, accept, suspend, remove, change roles.
- `asset/` — asset management: register, edit, test the login, delete.
- `policy/` — access policies, including the read-only view of policies another service consumes.
- `grant/` — issue, look up, revoke, clean up.

Rules:
- A new use case goes into the module of its domain. Don't create a module for it alone.
- A module is never named after one action (`lease/`, `cleanup/`, `login/`, `revoke/`), nor after a caller (`policy_source/` for "what service X reads" is still `policy/`).
- A module may hold several use case files for sub-groups of its domain (`member_usecase` and `invitation_usecase` in `member/`). Files inside a module don't import each other either.
- When in doubt, ask: "which business noun is this use case about?" That noun is the module.

### Dependency Rules (strictly enforced)

- ✅ `controllers/routes` → `application`, `shared`, `common`
- ✅ `controllers/guards`, `controllers/middleware` → `infrastructure`, `common` (HTTP plumbing, not business rules)
- ✅ `application` → its own module, `shared`, `infrastructure`, `common`
- ✅ `shared` → `infrastructure`, `common`
- ✅ `infrastructure` → `common`
- ❌ `controllers/routes` → `infrastructure` (NEVER)
- ❌ `application` module A → `application` module B (NEVER; also no imports between files of one module)
- ❌ `infrastructure` → `application`, `shared` or `controllers` (NEVER)
- ❌ `common` → anything above it

Enforce these with a layer-check script in CI (a forbidden import fails the build), not only by review. The script can also forbid vendor names (e.g. `keycloak`, `stripe`) outside `infrastructure/`.

### Shared Logic Rule

When two application modules need the same thing:
- **Business logic** (a rule, a permission check, a view type) → `shared/`.
- **Technical logic** (a query, an HTTP client, a parser) → `infrastructure/`.
- Duplicating a small piece in each module is acceptable and often clearer.

Modules never call each other.

```
application/order/  ──→  shared/pricing_rules  ←──  application/invoice/
        └────────────→  infrastructure/...  ←──────────────┘
```

### Ports and Providers

Every external dependency **except the service's own database** sits behind a port:
- the trait lives in `common/ports/<dep>.rs`;
- implementations live in `infrastructure/<dep>/` (e.g. `remote`, `mock`, a vendor name);
- a factory picks one from a `<DEP>_PROVIDER` setting (e.g. `MAIL_PROVIDER=smtp|log`).

Application code depends on the trait only. This makes providers swappable and gives tests a stand-in that behaves like the real thing.

### Data Across Layers

Each layer converts at its edge:
- infrastructure returns database models;
- a use case turns them into **its own types** and returns those, never DTOs or models;
- routes turn use case types into response DTOs.

A use case's input, output and error types live in its own file. A type moves to `shared/` only once a second module needs it.

### Entry Points Other Than HTTP

Background loops, queue consumers, timers and protocol listeners (a proxy, a socket server) are entry points, like routes:
- `main.rs` (or a thin controller) starts them and calls a use case;
- **their business rules stay in `application/`**, even when the work is about a protocol (for example "record a command before forwarding it", "cut the connection when access ends", "refuse if the audit write fails");
- only byte-level and transport mechanics stay in `infrastructure/` (framing, TLS, reading and writing messages).

### Layer Responsibilities

**`common/`**
- Config loading, app state / dependency container
- App-wide errors (database, internal) and constants
- Ports (traits for external dependencies)
- No business logic, no DB calls

**`controllers/`**
- Parse and validate requests, define DTOs
- Guards (authentication, per-route caller allowlists) and middleware
- Call one or more use cases, map their results and errors to responses
- No business logic

**`application/`**
- Enforce business rules and orchestrate steps
- One module per business domain; use case files per sub-group
- Testable without HTTP: through ports and a real or test database
- No SQL, no vendor SDKs, no wire formats

**`shared/`**
- Business logic or view types several modules need
- No HTTP, no SQL

**`infrastructure/`**
- All DB queries (repositories) and models
- External service clients, drivers, provider factories
- Protocol mechanics
- No business logic

### When Reviewing Code

Ask these questions for each piece of logic:

1. Does it parse a request or shape a response? → `controllers/`
2. Does it enforce a business rule or orchestrate steps? → `application/<domain>/`
3. Is it a business rule two domains need? → `shared/`
4. Does it query the DB, call an outside service, or handle bytes on the wire? → `infrastructure/`
5. Is it config, an app-wide error, or a port? → `common/`

Flag violations:
- Route handler containing business `if/else` → move to `application/`
- Use case building a query or calling a vendor SDK → move to `infrastructure/` behind a repository or port
- Two use case modules (or files of one module) importing each other → move the shared part to `shared/` or `infrastructure/`, or duplicate it
- A module named after one action or one caller → fold it into its domain module
- Business rules inside a protocol listener or worker in `infrastructure/` → move them to `application/`
- A use case returning a DTO or a database model → return its own type

---

## Part 2 — Language/Framework References

Load the appropriate file from `references/` based on the project:

| Stack | File |
|---|---|
| Rust + Axum + SQLx | `references/rust-axum-sqlx.md` |
| NestJS + TypeORM | `references/nestjs-typeorm.md` |

If the user's stack is not listed, apply Part 1 rules only and suggest creating a new reference file.

---

## Part 3 — Enforcement

The rules above are checked by a script, not only by reading. Treat its output as the ground truth
about layer violations.

- **`.groundwork/layers`** in the project root turns the check on. It is a `key=value` file:

  ```
  language=rust          # rust | typescript
  src=src                # source folder, relative to the project root
  vendors=stripe keycloak  # names allowed only under infrastructure/ (any case, comments included)
  ```

- **`scripts/check-layers.sh`** in the project runs every rule in Part 1 that can be read from imports
  (layer direction, modules not importing each other, files of one module not importing each other,
  nothing importing `controllers/` but the entry files, vendor names only in `infrastructure/`).
  Exit 0: passed. Exit 1: violations, each with file, line and the rule broken. Exit 2: bad config.
  Wire it into `make lint` and CI so a violation fails the build.
- **The groundwork hook** (Claude Code) runs the same check after every file edit inside `src/` of a
  project that has `.groundwork/layers`, and shows the violations straight away. When the project has
  its own `scripts/check-layers.sh`, that one runs; otherwise the plugin's copy does.
- **`backend-scaffold`** creates a new service with all of the above in place: the five layers, the
  config file, the check script, a negative test proving the check catches violations, and lint/CI.
  Use it for a new project instead of writing the skeleton by hand.

When the check fails, fix the code by moving it to the right layer (see "When Reviewing Code"). Never
edit the check script, its config or its vendor list to make a violation pass, unless the user asks.
