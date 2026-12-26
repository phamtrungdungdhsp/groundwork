//! Shared foundation: config, app state, app-wide errors, clock and ports. No business logic, no
//! database calls.

pub mod app_state;
pub mod clock;
pub mod config;
pub mod error;
pub mod ports;
