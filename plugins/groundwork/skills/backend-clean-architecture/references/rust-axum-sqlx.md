# Rust + Axum + SQLx Reference

## Project Structure

```
src/
├── main.rs                    # load config, build AppState, start the server and background tasks
├── lib.rs                     # pub mod common; controllers; application; shared; infrastructure;
├── common/
│   ├── mod.rs
│   ├── app_state.rs           # AppState: DB pool + Arc<dyn Port> for each external dependency
│   ├── config.rs              # settings read from the environment (incl. <DEP>_PROVIDER)
│   ├── error.rs               # app-wide errors only (DatabaseError, Internal)
│   ├── response.rs            # shared ErrorResponse
│   ├── clock.rs               # time source, swappable in tests
│   └── ports/
│       ├── mod.rs
│       └── {dep}.rs           # trait for one external dependency (mail, vault, queue, other service)
├── controllers/
│   ├── mod.rs                 # build the Router: merge each group's router(), apply middleware
│   └── {group}/               # one API group, named freely (checkout, admin, webhook); not one module
│       ├── mod.rs             # pub mod dto; pub mod routes;
│       ├── routes/            # always a folder, even with one file
│       │   ├── mod.rs         # router() for this group
│       │   └── {name}_route.rs
│       └── dto/               # always a folder, even with one file
│           ├── mod.rs
│           └── {name}_dto.rs  # request/response structs + conversions from use case types
├── application/
│   ├── mod.rs
│   └── {domain}/              # one business domain, e.g. member, asset, policy, grant, session
│       ├── mod.rs
│       ├── {domain}_usecase.rs
│       └── {subgroup}_usecase.rs   # optional, e.g. member/invitation_usecase.rs
├── shared/
│   ├── mod.rs
│   └── {rule}.rs              # business logic or view types several domains need
└── infrastructure/
    ├── mod.rs
    ├── http/                  # HTTP tools; the only part of infrastructure routes may use
    │   ├── mod.rs
    │   ├── guards/            # auth extractors, per-route caller allowlists (CurrentUser lives here)
    │   └── middleware/        # tower layers: tracing, request ids, limits
    ├── database/
    │   ├── mod.rs             # pool, migrations runner
    │   ├── migrations/        # NNNN_description.sql
    │   ├── models/
    │   │   └── {table}.rs     # sqlx::FromRow row structs
    │   └── repositories/
    │       └── {table}_repository.rs
    └── {dep}/                 # one folder per port, named like common/ports/{dep}.rs
        ├── mod.rs             # factory: from_config() picks by <DEP>_PROVIDER; called only by main.rs
        ├── remote.rs          # real implementation (or a vendor name, e.g. smtp.rs, paypal.rs)
        └── mock.rs            # stand-in implementing the same trait, behaves like the real thing
```

---

## Naming Conventions

| What | Pattern | Example |
|---|---|---|
| Application module | business domain noun | `member/`, `grant/` (never `revoke/`, `lease/`) |
| Use case file | `{domain}_usecase.rs` or `{subgroup}_usecase.rs` | `member_usecase.rs`, `invitation_usecase.rs` |
| Struct: use case | `{Domain}Usecase` | `MemberUsecase` |
| Use case error | `{Domain}Error`, in the use case file | `MemberError` |
| Route file | `{domain}_route.rs` | `member_route.rs` |
| DTO file | `{domain}_dto.rs` | `member_dto.rs` |
| Struct: request / response DTO | `{Action}{Resource}Request` / `...Response` | `InviteMemberRequest` |
| DB model file / struct | `{table}.rs` / `{Resource}Model` | `member.rs` / `MemberModel` |
| Repository file / struct | `{table}_repository.rs` / `{Resource}Repository` | `MemberRepository` |
| Port file / trait | `common/ports/{dep}.rs`, named like `infrastructure/{dep}/` / what it does, not the vendor | `ports/mail.rs` / `MailService` |
| Provider setting | `<DEP>_PROVIDER` | `MAIL_PROVIDER=smtp\|log` |

---

## Boilerplate Templates

### Use case (`application/{domain}/{domain}_usecase.rs`)

```rust
use uuid::Uuid;

use crate::common::app_state::AppState;
use crate::common::error::DatabaseError;
use crate::infrastructure::database::repositories::member_repository::MemberRepository;

/// The use case's own input and output types: never DTOs or DB models.
pub struct SuspendMember { pub organization_id: Uuid, pub member_id: Uuid, pub actor: Uuid }
pub struct MemberView { pub id: Uuid, pub email: String, pub status: String }

/// Why it failed, in business terms. Lives here, not in common/error.rs.
#[derive(Debug, PartialEq, Eq)]
pub enum MemberError { NotFound, NotAllowed, LastOwner, Internal }

impl From<DatabaseError> for MemberError {
    fn from(_: DatabaseError) -> Self { MemberError::Internal }
}

pub struct MemberUsecase<'a> { state: &'a AppState }

impl<'a> MemberUsecase<'a> {
    pub fn new(state: &'a AppState) -> Self { Self { state } }

    pub async fn suspend(&self, input: SuspendMember) -> Result<MemberView, MemberError> {
        // 1. Business rules (rights, invariants)
        // 2. Repositories for the DB, ports for everything else
        let repo = MemberRepository::new(&self.state.db);
        let member = repo.find(input.organization_id, input.member_id).await?
            .ok_or(MemberError::NotFound)?;
        // ... rules ...
        self.state.mail.send(/* ... */).await.ok(); // a port: Arc<dyn MailService>
        // 3. Convert the model into the use case's own type
        Ok(MemberView { id: member.id, email: member.email, status: "suspended".into() })
    }
}
```

### Route handler (`controllers/{group}/routes/{name}_route.rs`)

Here the group is `organization` (the organization admin API); it calls the `member` module, and
could call others.

```rust
use axum::{extract::{Path, State}, http::StatusCode, Json};
use uuid::Uuid;

use crate::application::member::member_usecase::{MemberError, MemberUsecase, SuspendMember};
use crate::common::app_state::AppState;
use crate::common::response::ErrorResponse;
use crate::controllers::organization::dto::member_dto::MemberResponse;
use crate::infrastructure::http::guards::user::CurrentUser; // infrastructure/http: allowed

pub async fn suspend_handler(
    State(state): State<AppState>,
    user: CurrentUser,
    Path((organization_id, member_id)): Path<(Uuid, Uuid)>,
) -> Result<Json<MemberResponse>, (StatusCode, Json<ErrorResponse>)> {
    let input = SuspendMember { organization_id, member_id, actor: user.id };
    match MemberUsecase::new(&state).suspend(input).await {
        Ok(view) => Ok(Json(MemberResponse::from(view))),
        Err(MemberError::NotFound) => Err(ErrorResponse::status(StatusCode::NOT_FOUND, "not_found")),
        Err(MemberError::NotAllowed) => Err(ErrorResponse::status(StatusCode::FORBIDDEN, "forbidden")),
        Err(MemberError::LastOwner) => Err(ErrorResponse::status(StatusCode::CONFLICT, "last_owner")),
        Err(MemberError::Internal) => Err(ErrorResponse::status(StatusCode::INTERNAL_SERVER_ERROR, "internal")),
    }
}
```

> No business `if/else` here: map input, call the use case, map the result.

### DTO (`controllers/{group}/dto/{name}_dto.rs`)

```rust
use serde::Serialize;
use crate::application::member::member_usecase::MemberView;

#[derive(Debug, Serialize)]
pub struct MemberResponse { pub id: uuid::Uuid, pub email: String, pub status: String }

impl From<MemberView> for MemberResponse {
    fn from(v: MemberView) -> Self { Self { id: v.id, email: v.email, status: v.status } }
}
```

### Repository (`infrastructure/database/repositories/{table}_repository.rs`)

Use the runtime query API (`sqlx::query_as::<_, T>`), not the `query!` macros: the macros need a database or an offline cache at compile time, which breaks a clean-checkout build.

```rust
use sqlx::PgPool;
use uuid::Uuid;

use crate::common::error::DatabaseError;
use crate::infrastructure::database::models::member::MemberModel;

pub struct MemberRepository<'a> { db: &'a PgPool }

impl<'a> MemberRepository<'a> {
    pub fn new(db: &'a PgPool) -> Self { Self { db } }

    pub async fn find(&self, organization_id: Uuid, id: Uuid) -> Result<Option<MemberModel>, DatabaseError> {
        sqlx::query_as::<_, MemberModel>(
            "SELECT id, email, status FROM members WHERE organization_id = $1 AND id = $2",
        )
        .bind(organization_id)
        .bind(id)
        .fetch_optional(self.db)
        .await
        .map_err(DatabaseError::from)
    }
}
```

> Repositories are created per call (`MemberRepository::new(&self.state.db)`): the struct only holds a `&PgPool`.

### Port, providers and factory

```rust
// common/ports/mail.rs
pub type MailFuture<'a> = std::pin::Pin<Box<dyn std::future::Future<Output = Result<(), MailError>> + Send + 'a>>;
pub trait MailService: Send + Sync {
    fn send<'a>(&'a self, message: &'a Mail) -> MailFuture<'a>;
}

// infrastructure/mail/mod.rs
pub fn from_config(config: &Config) -> Result<Arc<dyn MailService>, ConfigError> {
    match config.mail_provider.as_str() {
        "smtp" => Ok(Arc::new(smtp::SmtpMail::new(config)?)),
        "log" => Ok(Arc::new(log::LogMail)),
        other => Err(ConfigError::Invalid("MAIL_PROVIDER", other.into())),
    }
}
```

Both `SmtpMail` and `LogMail` implement `MailService`. The entry point is the only place that calls the
factory, and so the only place that chooses:

```rust
// common/app_state.rs
#[derive(Clone)]
pub struct AppState {
    pub db: PgPool,
    pub mail: Arc<dyn MailService>,
}

// main.rs: the wiring
let state = AppState { db, mail: mail::from_config(&config)? };
```

> Vendor names appear only under `infrastructure/`. The application sees `Arc<dyn MailService>` on
> `AppState`; no use case, route, `shared/` or other infrastructure folder imports `infrastructure::mail`.
> Tests build an `AppState` with the stand-in (`Arc::new(LogMail)`, or `MAIL_PROVIDER=log`); a test
> module may import it directly.

### Background task (`main.rs` + a use case)

```rust
// main.rs: start it; the loop's rules live in the use case
tokio::spawn(grant_usecase::run_safety_net(state.clone(), Duration::from_secs(60)));

// application/grant/grant_usecase.rs
pub async fn run_safety_net(state: AppState, every: Duration) {
    let mut tick = tokio::time::interval(every);
    loop {
        tick.tick().await;
        GrantUsecase::new(&state).clean_up_expired().await; // business rule: what counts as expired
    }
}
```

> The same applies to queue consumers and protocol listeners: the listener in `infrastructure/` reads and writes bytes, and calls into `application/` for every decision.

---

## Testing

- Integration tests live in `tests/` and run against a real test database (`DATABASE_URL`), through the real router or the use case.
- External dependencies use the provider's `mock` (or a stand-in server) that **behaves like the real thing**: it refuses what the real one refuses and returns nothing where the real one has nothing.
- One test per test-plan case, with the case ID in its name (`test_1_2_suspended_member_is_refused`).
- Shared test setup goes in `tests/support/`.

---

## Adding a Use Case — Checklist

1. Find its domain: "which business noun is this about?" Use that module; create a new one only for a new domain.
2. Add the method (and its input/output/error types) to `application/{domain}/{domain}_usecase.rs`, or to a sub-group file in that module.
3. Need the DB → a repository method in `infrastructure/database/repositories/`; need an outside service → a port in `common/ports/{dep}.rs`, implementations (real and mock) + factory in `infrastructure/{dep}/`, an `AppState` field set by the factory in `main.rs`.
4. Need a business rule another domain has → `shared/`.
5. Expose it in the API group it belongs to (an existing one, or a new `controllers/{group}/`): DTOs in `controllers/{group}/dto/`, a handler in `controllers/{group}/routes/`, the route in that folder's `router()`, with its guard from `infrastructure/http/guards/`.
6. Run the layer-check script.

---

## Common Violations to Flag

| Violation | Fix |
|---|---|
| `sqlx::query*` inside `application/` | Move to a repository in `infrastructure/` |
| `sqlx::query!` / `query_as!` macros | Use `sqlx::query_as::<_, T>()` (runtime) |
| Business `if/else` in `_route.rs` | Move to the use case |
| A module named after an action or a caller (`revoke/`, `lease/`, `policy_source/`) | Fold into its domain module |
| One use case module (or file) importing another | Move the shared part to `shared/` (business) or `infrastructure/` (technical), or duplicate it |
| Use case importing `controllers` or returning a DB model | Use the use case's own types; convert in the DTO with `From` |
| A route using `infrastructure::database` or a port implementation | Call a use case; from infrastructure a route uses only `infrastructure::http` |
| One API group importing another | Move what they share to `common/` or `application/` |
| Guard or middleware in `controllers/` | `infrastructure/http/guards/` or `infrastructure/http/middleware/` |
| `tokio::time::sleep` or `SystemTime::now()` in a test | Inject the `Clock` from `common/clock.rs`; wait on the completion signal |
| Domain error enums in `common/error.rs` | Keep them in the use case file; `common/error.rs` only for app-wide errors |
| Vendor SDK, HTTP client or crypto called in `application/` | Put it behind a port in `common/ports/`, implement in `infrastructure/` |
| Vendor name outside `infrastructure/` | Move it; the layer check should fail on it |
| Business rules inside a listener/worker in `infrastructure/` | Move them to `application/{domain}/`; keep only byte mechanics |
| `AppState` constructed inside a use case | Pass `&state` to `new()` |
| A use case, route or other module importing `infrastructure::{dep}` of a port (`PaypalProvider::new()`, `from_config`) | Use the port on `AppState`; only `main.rs` calls the factory |
| A mock that doesn't implement the port trait, or `if provider == "mock"` in a use case | The mock implements the trait; `main.rs` picks it by `<DEP>_PROVIDER` |
| `ErrorResponse` defined in a DTO file | `common/response.rs` |
| Repository functions as free functions | `struct {Resource}Repository<'a> { db: &'a PgPool }` |
