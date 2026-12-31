use std::sync::atomic::{AtomicU32, Ordering};

static SCOOPS: AtomicU32 = AtomicU32::new(0);

/// One more scoop of this version's sand, and which that is.
pub fn scoop() -> (u32, &'static str) {
    (
        SCOOPS.fetch_add(1, Ordering::SeqCst) + 1,
        env!("CARGO_PKG_VERSION"),
    )
}
