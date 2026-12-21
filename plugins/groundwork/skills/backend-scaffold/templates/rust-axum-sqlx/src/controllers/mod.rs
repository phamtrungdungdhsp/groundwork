//! Entry points: HTTP routes and their request and response shapes, one folder per API group
//! (`health/`, later `checkout/`, `admin/`, ...). A group is named by how the API is called, not by an
//! application module: one group may call use cases of several modules. Each group holds `routes/`
//! and `dto/`, always as folders. No business logic.

pub mod health;

use axum::Router;

use crate::common::app_state::AppState;

/// The whole HTTP API: merge each group's routes here.
pub fn router(state: AppState) -> Router {
    Router::new()
        .merge(health::routes::router())
        .with_state(state)
}
