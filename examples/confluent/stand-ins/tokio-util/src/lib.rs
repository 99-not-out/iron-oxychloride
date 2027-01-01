//! A stand-in for the crate `tokio-util`: its `CancellationToken`, without
//! tokens that are another's children.

pub mod sync {
    use std::fmt;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::Arc;
    use tokio::sync::Notify;

    #[derive(Default)]
    struct State {
        cancelled: AtomicBool,
        told: Notify,
    }

    /// Something that is called off once, for all that hold a copy of it.
    #[derive(Clone, Default)]
    pub struct CancellationToken(Arc<State>);

    impl CancellationToken {
        pub fn new() -> CancellationToken {
            CancellationToken::default()
        }

        pub fn cancel(&self) {
            self.0.cancelled.store(true, Ordering::SeqCst);
            self.0.told.notify_waiters();
        }

        pub fn is_cancelled(&self) -> bool {
            self.0.cancelled.load(Ordering::SeqCst)
        }

        /// Waits until it is called off.
        pub async fn cancelled(&self) {
            // (one that is made before the look at it is told of what comes after)
            let told = self.0.told.notified();
            if !self.is_cancelled() {
                told.await;
            }
        }
    }

    impl fmt::Debug for CancellationToken {
        fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            f.debug_struct("CancellationToken").field("is_cancelled", &self.is_cancelled()).finish()
        }
    }
}
