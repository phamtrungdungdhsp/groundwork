//! Technical tools: database, HTTP tools (guards, middleware), port implementations, provider
//! factories, protocol mechanics. A tool answers "what to do with this object", never "why": no
//! business logic. One infrastructure folder may use another, one way only.

pub mod database;
pub mod http;
