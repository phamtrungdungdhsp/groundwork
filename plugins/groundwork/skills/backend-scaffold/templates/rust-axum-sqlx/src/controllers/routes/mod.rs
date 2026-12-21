//! HTTP handlers, one folder per domain. They parse the request, call use cases and map results and
//! errors to responses. They never use infrastructure directly.

pub mod health;
