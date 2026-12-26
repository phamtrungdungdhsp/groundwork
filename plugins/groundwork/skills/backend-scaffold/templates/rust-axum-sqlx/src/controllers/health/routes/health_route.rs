use axum::Json;

use crate::controllers::health::dto::health_dto::HealthResponse;

/// Liveness: answers as soon as the process serves HTTP. It does not touch the database.
#[allow(clippy::unused_async)] // axum handlers are async functions
pub async fn health() -> Json<HealthResponse> {
    Json(HealthResponse { status: "ok" })
}
