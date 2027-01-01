//! A stand-in for the crate `tokio`, in plain Rust over `std`: tasks, timers,
//! channels, locks and TCP streams, with the names and the ways of tokio's.
//!
//! What waits for the system, a socket that is read or a name that is looked
//! up, does so in a thread of its own, since `std` has no way to wait for
//! several at once. So this is for some connections, and not for thousands.

pub mod io;
mod macros;
pub mod net;
pub mod runtime;
pub mod sync;
pub mod task;
pub mod time;

#[doc(hidden)]
pub use macros::{first_of, First, MaybeDone, Nobody, Race};
pub use task::spawn;
