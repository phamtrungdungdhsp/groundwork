//! Entry points: HTTP routes, their request and response shapes, guards and middleware. No business
//! logic.

pub mod dto;
pub mod guards;
pub mod middleware;
pub mod routes;

use axum::Router;

use crate::common::app_state::AppState;

/// The whole HTTP API: merge each domain's routes here.
pub fn router(state: AppState) -> Router {
    Router::new()
        .merge(routes::health::routes())
        .with_state(state)
}
