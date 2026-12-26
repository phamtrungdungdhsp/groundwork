//! The service's own `PostgreSQL` database: pool and migrations. Add `models/` (row structs) and
//! `repositories/` (queries) here as tables appear.

use std::time::Duration;

use sqlx::PgPool;
use sqlx::postgres::PgPoolOptions;

use crate::common::error::DatabaseError;

/// How long to wait for a database connection before giving up.
const ACQUIRE_TIMEOUT: Duration = Duration::from_secs(5);

/// Opens the connection pool. Connections are made on demand, so the service starts while the
/// database is still coming up and picks it up when it is back.
///
/// # Errors
/// Returns an error when the URL is malformed.
pub fn connect_lazy(database_url: &str) -> Result<PgPool, DatabaseError> {
    PgPoolOptions::new()
        .max_connections(10)
        .acquire_timeout(ACQUIRE_TIMEOUT)
        .connect_lazy(database_url)
        .map_err(|error| DatabaseError::Connection(error.to_string()))
}

/// Applies pending migrations from `migrations/`. Already-applied migrations are skipped.
///
/// # Errors
/// Returns an error when the database is unreachable or a migration fails.
pub async fn migrate(pool: &PgPool) -> Result<(), DatabaseError> {
    sqlx::migrate!("src/infrastructure/database/migrations")
        .run(pool)
        .await
        .map_err(|error| DatabaseError::Migration(error.to_string()))
}
