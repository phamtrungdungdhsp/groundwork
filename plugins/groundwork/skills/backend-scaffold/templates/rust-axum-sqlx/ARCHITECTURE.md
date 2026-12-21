# Architecture

__TITLE__ follows the groundwork clean architecture: five layers, application modules by business
domain, and every outside dependency except the service's own database behind a port.

```
controllers/ → application/ → shared/ → infrastructure/ → common/
                     └──────────────────────────────────→ common/ (ports, errors, config)
```

| Layer | Holds | May use |
|---|---|---|
| `src/common/` | config, app state, app-wide errors, clock, `ports/` (traits for outside dependencies) | nothing above it |
| `src/controllers/` | `routes/` (HTTP handlers), `dto/`, `guards/`, `middleware/` | routes: application, shared, common, dto. guards/middleware: infrastructure, common, dto |
| `src/application/` | use cases, one module per business domain (`member/`, `invoice/`) | its own module, shared, infrastructure, common |
| `src/shared/` | business rules or view types several modules need | infrastructure, common |
| `src/infrastructure/` | database (pool, migrations, models, repositories), port implementations, provider factories | common |

Rules that are easy to break:

- A module is a business noun, never an action (`revoke/`, `cleanup/`) or a caller.
- Application modules never import each other, and files of one module never import each other:
  shared rules go to `shared/`, shared technical code to `infrastructure/`, or duplicate a small piece.
- A use case returns its own types, never a DTO or a database model; routes map them to DTOs.
- Business rules of background jobs and listeners stay in `application/`, not in `infrastructure/`.
- Vendor names (listed in `.groundwork/layers`) appear only under `infrastructure/`.

## Where things go

- New outside dependency: trait in `src/common/ports/<dep>.rs`, implementations in
  `src/infrastructure/<dep>/` (real one and a stand-in), a factory picking one by `<DEP>_PROVIDER`,
  and an `Arc<dyn Trait>` field in `AppState`.
- New table: a migration in `src/infrastructure/database/migrations/`, a model and a repository
  under `src/infrastructure/database/`.
- New domain: `src/application/<domain>/<domain>_usecase.rs`, `src/controllers/dto/<domain>_dto.rs`,
  `src/controllers/routes/<domain>/`, merged in `controllers::router`.

## Enforcement

`scripts/check-layers.sh` reads `.groundwork/layers` and fails on any forbidden import, with file,
line and rule. It runs in `make lint` and CI; `scripts/test-check-layers.sh` proves it still catches
violations. Fix a violation by moving the code; don't loosen the check.
