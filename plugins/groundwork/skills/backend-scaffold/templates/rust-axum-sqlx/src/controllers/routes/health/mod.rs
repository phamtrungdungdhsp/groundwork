pub mod health_route;

use axum::Router;
use axum::routing::get;

use crate::common::app_state::AppState;

pub fn routes() -> Router<AppState> {
    Router::new().route("/health", get(health_route::health))
}
