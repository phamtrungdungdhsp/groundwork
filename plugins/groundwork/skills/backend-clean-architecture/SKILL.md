---
name: backend-clean-architecture
description: >
  Enforce and apply a layered Clean Architecture (common / controllers / application / shared /
  infrastructure) across backend projects, with application modules bounded by business domain,
  API groups in controllers, HTTP guards and middleware in infrastructure/http, and no cycles.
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

The general rules come first and hold for every stack. "Per framework" at the end says how each
stack lays them out; the stack's reference file in Part 2 has the full tree and boilerplate.

### General rules

#### Layer Map

```
controllers/ → application/ → shared/ → infrastructure/ → common/
                     └──────────────────────────────────→ common/ (ports, errors, config)
```

| Layer | Role | Owns |
|---|---|---|
| `common/` | Shared foundation | Config, app state, app-wide errors, constants, clock, **ports** (interfaces infrastructure implements) |
| `controllers/` | Entry points | API groups: each holds its HTTP handlers and request/response shapes |
| `application/` | Business logic | Use cases, grouped into one module per business domain |
| `shared/` | Shared business logic | Rules or view types that several application modules need (e.g. a permission check) |
| `infrastructure/` | Technical tools | DB repositories and models, external services, drivers, protocol byte mechanics, provider factories, and `infrastructure/http/` (guards, middleware) |

#### Application answers "why", infrastructure answers "what to do with this object"

Business flow lives in `application/`. Infrastructure is a tool that does what it is asked to an
object, and never needs to know why. Take a payment:

- the use case in `application/payment/` checks the user's balance through the wallet repository,
  then asks the payment provider to create the payment, then updates the balance through the wallet
  repository. That sequence, and the rules between its steps, is the business;
- infrastructure only queries the wallet and calls the provider's "create payment".

So a use case may call ORM primitives such as `findOne` and `update` directly: they are simple and
anyone reading them understands them. Don't wrap them in business-named repository methods; you
would end up wrapping the same `findOne` many times, differing only in their conditions. Add a
repository method only for a query the ORM can't express clearly. Infrastructure is not grouped by
business domain either: `infrastructure/database/`, `infrastructure/mail/`, one folder per tool.

#### Modules: one business domain each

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

#### API groups in controllers

A folder in `controllers/` is an **API group**, named by how the API is called (`checkout/`,
`admin/`, `webhook/`), not by an application module. Groups are **not tied 1:1 to application
modules**: `controllers/checkout/` may call use cases of several modules (`wallet` and `payment`),
and one module may serve several groups. That leaves room for the edge cases a 1:1 mapping can't
hold. A group never imports another group; what two groups share goes to `common/` or `application/`.

#### Guards and middleware are HTTP tools

Guards (authentication, per-route caller allowlists) and middleware (tracing, request ids, limits,
error rendering) answer "what to do with this request", so they live in `infrastructure/http/`
(`guards/`, `middleware/`). They never use `application/`. The type a guard hands to a route (for
example `CurrentUser`) lives next to the guard.

#### Dependency Rules (strictly enforced)

- ✅ routes / controllers → `application`, `shared`, `common`, their own group, and from infrastructure **only `infrastructure/http/`**: the only exception, so a route can use a guard
- ✅ `application` → its own module, `shared`, `infrastructure`, `common`
- ✅ `shared` → `infrastructure`, `common`
- ✅ `infrastructure` → `common`, and other infrastructure folders one way (`infrastructure/mail` may use `infrastructure/database` to store what it sent)
- ❌ routes / controllers → any other part of `infrastructure` (repositories, port implementations) (NEVER)
- ❌ one API group → another API group (NEVER)
- ❌ `application` module A → `application` module B (NEVER; also no imports between files of one module)
- ❌ `infrastructure` → `application`, `shared` or `controllers` (NEVER)
- ❌ `common` → anything above it
- ❌ anything but the wiring code (Rust: `main.rs`; NestJS: `app.module.ts` or a domain's `*.module.ts`) and tests → a port implementation in `infrastructure/<dep>/` (NEVER; depend on the port in `common/ports/<dep>`)
- ❌ **sibling cycles** anywhere: children of one folder (files or folders, at any depth) may use each other one way only. `mail → database` is fine; `mail → database → mail` is not, and neither is a longer cycle such as a → b → c → a. A cycle removes the order in which the code can be read; break it by moving what both sides need into one of them or one level down.

Enforce these with a layer-check script in CI (a forbidden import fails the build), not only by review. The script can also forbid vendor names (e.g. `keycloak`, `stripe`) outside `infrastructure/`.

#### Shared Logic Rule

When two application modules need the same thing:
- **Business logic** (a rule, a permission check, a view type) → `shared/`.
- **Technical logic** (a query, an HTTP client, a parser) → `infrastructure/`.
- Duplicating a small piece in each module is acceptable and often clearer.

Modules never call each other.

```
application/order/  ──→  shared/pricing_rules  ←──  application/invoice/
        └────────────→  infrastructure/...  ←──────────────┘
```

#### Ports, providers and wiring

Every external dependency **except the service's own database** sits behind a port, and every way of
providing it implements that one port. Take payments, with PayPal in production and a mock for local
runs and tests:

- the interface lives in `common/ports/<dep>`, named by what it does, never by the vendor:
  `common/ports/payment` holds `PaymentProvider` (`charge`, `refund`);
- every implementation lives in `infrastructure/<dep>/`, the folder named like the port file:
  `PaypalProvider` and `MockPaymentProvider` in `infrastructure/payment/`, both implementing
  `PaymentProvider`, and nothing more that callers need;
- the mock is a full implementation, not a test-only class with another shape: it behaves like the
  real thing (refuses what PayPal refuses) and is picked the same way, `PAYMENT_PROVIDER=paypal|mock`;
- a factory in `infrastructure/<dep>/` picks one from the `<DEP>_PROVIDER` setting; an unknown value
  fails at start-up.

**Only the wiring code creates and chooses an implementation.** Nothing else names `PaypalProvider`,
`MockPaymentProvider` or the factory: not a use case, a controller, `shared/`, nor another
infrastructure folder. They get the port, already built.

- **Rust:** the entry point (`main.rs`) calls the factory and puts the result on the app state
  (`AppState { payment: Arc<dyn PaymentProvider>, .. }`). Use cases read `state.payment`.
- **NestJS:** follow Nest's module pattern. `infrastructure/<dep>/` has a provider module whose
  factory binds the port token (`PAYMENT`) and exports it; the domain module that needs it
  (`application/payment/payment.module.ts`) imports that provider module. `app.module.ts` may wire it
  too. Use cases inject the token with `@Inject(PAYMENT)`.
- **Tests** wire a stand-in the same way, where they build the app or the use case: pick the mock by
  setting, put it on a test app state, or override the token. A test file may import the mock
  directly. Never switch on the provider inside a use case (`if provider == "mock"`).

Application code depends on the interface only. This makes providers swappable and gives tests a stand-in that behaves like the real thing.

The app state (`AppState` or the DI container) is a plain container: every field public, no methods
that keep state of their own. It hands out repositories and ports; it doesn't do work.

#### Data Across Layers

Each layer converts at its edge:
- infrastructure returns database models;
- a use case turns them into **its own types** and returns those, never DTOs or models;
- routes turn use case types into response DTOs.

A use case's input, output and error types live in its own file. A type moves to `shared/` only once a second module needs it.

#### Entry Points Other Than HTTP

Background loops, queue consumers, timers and protocol listeners (a proxy, a socket server) are entry points, like routes:
- the entry file (or a thin controller) starts them and calls a use case;
- **their business rules stay in `application/`**, even when the work is about a protocol (for example "record a command before forwarding it", "cut the connection when access ends", "refuse if the audit write fails");
- only byte-level and transport mechanics stay in `infrastructure/` (framing, TLS, reading and writing messages).

#### Time in tests

Tests never `sleep` and never read the real clock. Code that depends on time takes a `Clock` from
`common/` (or the app state), and a test passes a fixed or stepped one. Code that waits for work to
finish waits for the signal that says it finished (a channel, a returned future, a stored record),
not for a delay.

#### Layer Responsibilities

**`common/`**
- Config loading, app state / dependency container
- App-wide errors (database, internal) and constants
- Ports (interfaces for external dependencies), clock
- No business logic, no DB calls

**`controllers/`**
- Parse and validate requests, define DTOs
- Call one or more use cases, map their results and errors to responses
- No business logic

**`application/`**
- Enforce business rules and orchestrate steps ("why")
- One module per business domain; use case files per sub-group
- Testable without HTTP: through ports and a real or test database
- No SQL strings or query builders, no vendor SDKs, no wire formats (ORM primitives such as `findOne` are fine)

**`shared/`**
- Business logic or view types several modules need
- No HTTP, no SQL

**`infrastructure/`**
- All DB access (repositories) and models
- External service clients, drivers, provider factories
- HTTP tools in `infrastructure/http/`: guards, middleware
- Protocol mechanics
- No business logic ("what to do with this object", never "why")

#### When Reviewing Code

Ask these questions for each piece of logic:

1. Does it parse a request or shape a response? → the API group in `controllers/` (NestJS: `application/<domain>/`)
2. Does it enforce a business rule or orchestrate steps? → `application/<domain>/`
3. Is it a business rule two domains need? → `shared/`
4. Does it authenticate a request or handle it for every route? → `infrastructure/http/`
5. Does it query the DB, call an outside service, or handle bytes on the wire? → `infrastructure/`
6. Is it config, an app-wide error, a port or the clock? → `common/`

Flag violations:
- Route handler containing business `if/else` → move to `application/`
- A route or controller using a repository or a port implementation → call a use case instead
- Use case building raw SQL or calling a vendor SDK → move to `infrastructure/` behind a repository or port
- A use case, controller or other infrastructure folder creating or importing a concrete provider (`new PaypalProvider()`, `MockPaymentProvider`, the factory) → depend on the port; create it in the wiring code
- A mock with another shape than the real provider, or a use case branching on which provider is used → make the mock implement the same port, choose it by `<DEP>_PROVIDER` in the wiring code
- Two use case modules (or files of one module) importing each other → move the shared part to `shared/` or `infrastructure/`, or duplicate it
- Two sibling folders or files using each other, directly or around a loop → break the cycle
- A module named after one action or one caller → fold it into its domain module
- Business rules inside a protocol listener or worker in `infrastructure/` → move them to `application/`
- A use case returning a DTO or a database model → return its own type
- A test that sleeps or reads the real clock → inject a `Clock`, or wait for the completion signal

### Per framework

- **Rust + Axum:** `controllers/<group>/routes/` and `controllers/<group>/dto/`, always folders, even
  with one file, so the layout looks the same at every size. Guards are extractors and middleware is
  tower layers, in `infrastructure/http/guards/` and `infrastructure/http/middleware/`.
- **NestJS:** there is no `controllers/` folder. A Nest module must declare its controller and its
  providers together, so the controller, the module and `dto/` live in `application/<domain>/` next
  to the use cases: here, and only here, the HTTP code follows the business domain. Those HTTP files
  may import the other files of their module and, from infrastructure, only `infrastructure/http/`.
  Use case files keep every application rule. Guards, middleware, the exception filter and the HTTP
  setup live in `infrastructure/http/`. The project's `.groundwork/layers` says `framework=nestjs`.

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
  language=rust            # rust | typescript
  framework=nestjs         # optional; NestJS layout (controllers in application/<domain>/)
  src=src                  # source folder, relative to the project root
  vendors=stripe keycloak  # names allowed only under infrastructure/ (any case, comments included)
  exception=controllers/legacy   # optional, repeatable: a temporary exception (see below)
  ```

- **`scripts/check-layers.sh`** in the project runs every rule in Part 1 that can be read from imports
  (layer direction, the `infrastructure/http/` exception, API groups not importing each other,
  modules and files of one module not importing each other, port implementations in
  `infrastructure/<dep>/` named only by the wiring code and tests, sibling cycles with the import behind
  each step, nothing importing `controllers/` but the entry files, vendor names only in
  `infrastructure/`). Exit 0: passed. Exit 1: violations, each with file, line and the rule broken.
  Exit 2: bad config. Wire it into `make lint` and CI so a violation fails the build.
- **The groundwork hook** (Claude Code) runs the same check after every file edit inside `src/` of a
  project that has `.groundwork/layers`, and shows the violations straight away. When the project has
  its own `scripts/check-layers.sh`, that one runs; otherwise the plugin's copy does.
- **`backend-scaffold`** creates a new service with all of the above in place: the five layers, the
  config file, the check script, a negative test proving the check catches violations, and lint/CI.
  Use it for a new project instead of writing the skeleton by hand. On a project that already exists
  it audits the layout instead, and suggests each change.

### Temporary exceptions of a project

An `exception=<path inside src>` line is a temporary exception the user chose to keep for that
project, usually written by `backend-scaffold` after an audit, with the reason and date in a comment.
The check still lists violations in that path, apart, but they don't fail it; a cycle is an exception
when one of its steps is in that path. While it is there:

- respect it: the existing code in that path stays as the user wants, and you don't raise it again on
  every edit or in every plan (mention it once, when it is relevant to the task at hand);
- new code still follows the rules: an exception covers what exists, not what you add;
- to clean it up, when the user asks, move the code to the right place and remove the line that
  names it (`exception=...`) in the same change.

When the check fails, fix the code by moving it to the right layer (see "When Reviewing Code"). Never
edit the check script, its config, its vendor list or its exceptions to make a violation pass, unless
the user asks.
