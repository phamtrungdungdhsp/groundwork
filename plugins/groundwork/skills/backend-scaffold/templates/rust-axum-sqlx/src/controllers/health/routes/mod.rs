//! HTTP handlers of this group. They parse the request, call use cases and map results and errors to
//! responses. From infrastructure they use only `infrastructure::http` (guards, middleware).

pub mod health_route;

use axum::Router;
use axum::routing::get;

use crate::common::app_state::AppState;

pub fn router() -> Router<AppState> {
    Router::new().route("/health", get(health_route::health))
}
