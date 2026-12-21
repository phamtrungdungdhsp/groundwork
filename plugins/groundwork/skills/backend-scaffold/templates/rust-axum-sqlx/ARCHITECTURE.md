# Architecture

__TITLE__ follows the groundwork clean architecture. The general rules come first; "In this
project" says how this stack lays them out.

## General rules

```
controllers/ → application/ → shared/ → infrastructure/ → common/
                     └──────────────────────────────────→ common/ (ports, errors, config)
```

- **application answers "why"**: the business steps and the rules between them, one module per
  business domain (`wallet/`, `payment/`), named by a noun, never an action or a caller.
- **infrastructure answers "what to do with this object"**: query the wallet, call the payment
  provider, send the mail. One folder per tool, never per business domain. A use case may call ORM
  primitives (`findOne`, `update`) directly; don't wrap them in business-named methods.
- **API groups** in controllers are named by how the API is called (`checkout/`, `admin/`) and are
  not tied 1:1 to application modules: one group may call several modules.
- **Guards and middleware** are HTTP tools in `infrastructure/http/`. Routes and controllers may use
  `infrastructure/http/` and no other part of infrastructure: that is the only exception.
- Application modules never import each other, and files of one module never import each other:
  shared rules go to `shared/`, shared technical code to `infrastructure/`, or duplicate a small piece.
- **No sibling cycles**: children of one folder may use each other one way only (`infrastructure/mail`
  may use `infrastructure/database`, not the other way round as well), at any depth.
- A use case returns its own types, never a DTO or a database model.
- Every outside dependency except the service's own database sits behind a port in `common/ports/`.
- One port, many implementations: the real provider and its mock (`PaypalProvider`,
  `MockPaymentProvider`) both implement the port trait, live in `infrastructure/<dep>/` and are picked
  by `<DEP>_PROVIDER`. Only `main.rs` calls the factory and puts the result on `AppState`; use cases
  use the port from `AppState`. Tests build an `AppState` with the mock.
- Tests never sleep or read the real clock: inject the clock, wait for the completion signal.
- Vendor names (listed in `.groundwork/layers`) appear only under `infrastructure/`.

## In this project

| Layer | Holds | May use |
|---|---|---|
| `src/common/` | config, app state (a plain container, all fields public), app-wide errors, clock, `ports/` | nothing above it |
| `src/controllers/<group>/` | `routes/` (handlers) and `dto/`, always folders | application, shared, common, its own group, `infrastructure/http` |
| `src/application/<domain>/` | use cases | its own module, shared, infrastructure, common |
| `src/shared/` | business rules or view types several modules need | infrastructure, common |
| `src/infrastructure/` | `http/` (guards: extractors, middleware: tower layers), `database/` (pool, migrations, models, repositories), port implementations, provider factories | common, other infrastructure folders one way |

## Where things go

- New outside dependency: trait in `src/common/ports/<dep>.rs`, implementations in
  `src/infrastructure/<dep>/` (real one and a mock, both implementing the trait), a factory picking
  one by `<DEP>_PROVIDER`, an `Arc<dyn Trait>` field in `AppState`, set in `main.rs`.
- New table: a migration in `src/infrastructure/database/migrations/`, a model and a repository
  under `src/infrastructure/database/`.
- New use case: `src/application/<domain>/<domain>_usecase.rs` (or a sub-group file in the module).
- New endpoint: in the API group it belongs to, `src/controllers/<group>/routes/` and
  `src/controllers/<group>/dto/`; a new group is merged in `controllers::router`.
- New guard or middleware: `src/infrastructure/http/guards/` or `src/infrastructure/http/middleware/`.

## Enforcement

`scripts/check-layers.sh` reads `.groundwork/layers` and fails on any forbidden import or sibling
cycle, with file, line and rule. It runs in `make lint` and CI; `scripts/test-check-layers.sh` proves
it still catches violations. Fix a violation by moving the code; don't loosen the check. An
`exception=<path>` line in `.groundwork/layers` is a temporary exception the team chose to keep: it
is listed apart and doesn't fail the check, and new code still follows the rules.
