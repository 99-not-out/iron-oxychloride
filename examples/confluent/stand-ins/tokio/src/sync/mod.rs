//! Channels, locks, and being told of something.

pub mod mpsc;
mod mutex;
mod notify;
pub mod oneshot;
pub mod watch;

pub use mutex::{Mutex, MutexGuard, OwnedMutexGuard, TryLockError};
pub use notify::{futures, Notify};
