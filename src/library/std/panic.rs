// std::panic: a panic that is caught.

use crate::any::Any;

// (the closure is the call's own, to drop)
#[std]
#[drops]
#[lisp = "catch-unwind"]
pub fn catch_unwind<F: FnOnce() -> R, R>(f: F) -> Result<R, Box<dyn Any + Send>>;

// (In Rust a struct, with what it vouches for inside it. Here that passes
// through as it is, and nothing is asked of a closure that a panic may leave
// half done: docs/known-gaps.md.)
#[drops]
pub fn AssertUnwindSafe<F>(vouched_for: F) -> F;

unsupported! { trait RefUnwindSafe, UnwindSafe; type Location, PanicInfo; }
#[std] #[unsupported] pub struct PanicHookInfo;
#[std] #[unsupported] pub fn panic_any();
#[std] #[unsupported] pub fn resume_unwind();
#[std] #[unsupported] pub fn set_hook();
#[std] #[unsupported] pub fn take_hook();
