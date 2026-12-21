# Architecture

__TITLE__ follows the groundwork clean architecture: five layers, application modules by business
domain, and every outside dependency except the service's own database behind a port.

```
controllers/ → application/ → shared/ → infrastructure/ → common/
                     └──────────────────────────────────→ common/ (ports, errors, config)
```

| Layer | Holds | May use |
|---|---|---|
| `src/common/` | config, app-wide errors, clock, `ports/` (interface + token per outside dependency) | nothing above it |
| `src/controllers/` | `routes/<domain>/` (controller + Nest module), `dto/`, `guards/`, `middleware/` | routes: application, shared, common, dto. guards/middleware: infrastructure, common, dto |
| `src/application/` | use cases, one folder per business domain (`member/`, `invoice/`) | its own folder, shared, infrastructure, common |
| `src/shared/` | business rules or view types several domains need | infrastructure, common |
| `src/infrastructure/` | database (DataSource, entities, repositories, migrations), port implementations, provider factories | common |

Rules that are easy to break:

- A domain folder is a business noun, never an action (`revoke/`, `cleanup/`) or a caller.
- Use case files never import another domain's files or another use case file of their own domain:
  shared rules go to `shared/`, shared technical code to `infrastructure/`, or duplicate a small piece.
- `<domain>.module.ts` lives in `controllers/routes/<domain>/` (it lists the controller) and registers
  the use cases as providers. Repositories and port implementations come from `@Global()` modules in
  `infrastructure/`, imported once in `app.module.ts`, so routes never import infrastructure.
- A use case returns its own types and throws its own `<Domain>Error`, never an entity, a DTO or an
  HTTP exception; the controller maps them.
- Vendor names (listed in `.groundwork/layers`) appear only under `infrastructure/`.

## Where things go

- New outside dependency: interface + `Symbol` token in `src/common/ports/<dep>.port.ts`,
  implementations in `src/infrastructure/<dep>/` (real one and a stand-in) and a `@Global()` factory
  module picking one by `<DEP>_PROVIDER`, imported in `app.module.ts`.
- New table: an entity in `src/infrastructure/database/entities/`, a repository in
  `src/infrastructure/database/repositories/` registered in `DatabaseModule`, and a migration.
- New domain: `src/application/<domain>/<domain>.usecase.ts`, `src/controllers/dto/<domain>.dto.ts`,
  `src/controllers/routes/<domain>/` (controller + module), the module added to `app.module.ts`.

## Enforcement

`scripts/check-layers.sh` reads `.groundwork/layers` and fails on any forbidden import, with file,
line and rule. It runs in `npm run lint` and CI; `scripts/test-check-layers.sh` proves it still
catches violations. Fix a violation by moving the code; don't loosen the check.
