//! HTTP tools shared by every API group: guards (authentication extractors, caller allowlists) and
//! middleware (tracing, request ids, limits). Routes in `controllers` may use this folder, and only
//! this one, from infrastructure. Never application.

pub mod guards;
pub mod middleware;
