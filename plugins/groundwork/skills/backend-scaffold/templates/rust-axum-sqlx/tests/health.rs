//! The HTTP API answers `/health` without a database.

use axum::body::Body;
use axum::http::{Request, StatusCode};
use http_body_util::BodyExt;
use tower::ServiceExt;

use __CRATE__::common::app_state::AppState;
use __CRATE__::controllers;
use __CRATE__::infrastructure::database;

#[tokio::test]
async fn health_answers_ok_without_a_database() {
    let db = database::connect_lazy("postgres://nobody@127.0.0.1:1/none").unwrap();
    let app = controllers::router(AppState::new(db));

    let response = app
        .oneshot(Request::get("/health").body(Body::empty()).unwrap())
        .await
        .unwrap();

    assert_eq!(response.status(), StatusCode::OK);
    let body = response.into_body().collect().await.unwrap().to_bytes();
    let json: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert_eq!(json["status"], "ok");
}
