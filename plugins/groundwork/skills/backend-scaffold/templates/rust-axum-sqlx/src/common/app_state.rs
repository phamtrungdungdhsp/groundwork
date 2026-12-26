use sqlx::PgPool;

/// What every handler can reach: the database pool, and one `Arc<dyn Port>` per outside dependency
/// once the service has some (for example `pub mail: Arc<dyn MailService>`).
#[derive(Clone)]
pub struct AppState {
    pub db: PgPool,
}

impl AppState {
    #[must_use]
    pub fn new(db: PgPool) -> Self {
        Self { db }
    }
}
