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
- One port, many implementations: the real provider and its mock (`PaypalPayment`, `MockPayment`)
  both implement the port, live in `infrastructure/<dep>/` and are picked by `<DEP>_PROVIDER`. Only
  the wiring names them: a domain's `*.module.ts` (importing the provider module) or `app.module.ts`.
  Use cases inject the port token; tests may override the token or import the mock.
- Tests never sleep or read the real clock: inject the clock, wait for the completion signal.
- Vendor names (listed in `.groundwork/layers`) appear only under `infrastructure/`.

## In this project

NestJS needs a module to declare its controller and providers together, so the HTTP code of a domain
lives in the domain's folder, and there is no `controllers/` folder. `.groundwork/layers` says
`framework=nestjs`.

| Layer | Holds | May use |
|---|---|---|
| `src/common/` | config, app-wide errors, clock, `ports/` (interface + token per outside dependency) | nothing above it |
| `src/application/<domain>/` | `<domain>.usecase.ts` (use cases), `<domain>.controller.ts`, `<domain>.module.ts`, `dto/` | use cases: shared, infrastructure, common (no other file of the module). Controller, module, dto/: the other files of the module, shared, common, `infrastructure/http` |
| `src/shared/` | business rules or view types several domains need | infrastructure, common |
| `src/infrastructure/` | `http/` (guards, middleware, the exception filter, `http-app.ts`), `database/` (DataSource, entities, repositories, migrations), port implementations, provider factories | common, other infrastructure folders one way |

- A use case never imports its controller, DTO or module; the arrow goes from the HTTP files to it.
- Repositories and port implementations come from `@Global()` modules in `infrastructure/`, imported
  once in `app.module.ts`, so domain modules never import them.
- A use case throws its own `<Domain>Error`, never an HTTP exception; the controller maps it.

## Where things go

- New outside dependency: interface + `Symbol` token in `src/common/ports/<dep>.port.ts`,
  implementations in `src/infrastructure/<dep>/` (real one and a mock, both implementing it) and a
  provider module binding the token by `<DEP>_PROVIDER`, imported by the domain modules that need it.
- New table: an entity in `src/infrastructure/database/entities/`, a repository in
  `src/infrastructure/database/repositories/` registered in `DatabaseModule`, and a migration.
- New domain: `src/application/<domain>/` with `<domain>.usecase.ts`, `<domain>.controller.ts`,
  `<domain>.module.ts` and `dto/<domain>.dto.ts`, the module added to `app.module.ts`.
- New guard or middleware: `src/infrastructure/http/guards/` or `src/infrastructure/http/middleware/`.

## Enforcement

`scripts/check-layers.sh` reads `.groundwork/layers` and fails on any forbidden import or sibling
cycle, with file, line and rule. It runs in `npm run lint` and CI; `scripts/test-check-layers.sh`
proves it still catches violations. Fix a violation by moving the code; don't loosen the check. An
`exception=<path>` line in `.groundwork/layers` is a temporary exception the team chose to keep: it
is listed apart and doesn't fail the check, and new code still follows the rules.
