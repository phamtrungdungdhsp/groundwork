# __TITLE__

A Rust service (Axum + SQLx + PostgreSQL), organized in five layers: see [ARCHITECTURE.md](ARCHITECTURE.md).

## Run

```bash
cp .env.example .env        # then set DATABASE_URL to a PostgreSQL database
set -a; . ./.env; set +a
cargo run
curl http://localhost:8080/health   # {"status":"ok"}
```

Settings (environment variables):

- `DATABASE_URL` (required): PostgreSQL connection string. Connections are opened on demand.
- `BIND_ADDR` (default `0.0.0.0:8080`): address to listen on.
- `RUN_MIGRATIONS` (default `true`): apply the migrations in `src/infrastructure/database/migrations/` at start.
  The service exits with an error if they can't be applied. With `false` it starts without touching the database.
- `RUST_LOG` (default `info`): log filter.

## Check

```bash
make test     # cargo test
make lint     # format, layer check, clippy (warnings are errors)
make check-layers   # layer check, plus the negative test proving it still catches violations
```
