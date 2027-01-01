//! A stand-in for the crate `futures-util`: `now_or_never` and `catch_unwind`
//! of its `FutureExt`, and `join_all`.

pub mod future;

pub use future::FutureExt;
