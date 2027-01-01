// std::panic: a panic that is caught.

use crate::any::Any;
use crate::boxed::Box;
use crate::fmt::{Debug, Display};
use crate::hash::Hash;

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

// A panic that carries a value, and one that goes on with what was caught.
#[std]
pub fn panic_any<M: Any + Send>(carried: M) -> !;
#[std]
#[lisp = "resume-unwind"]
pub fn resume_unwind(carried: Box<dyn Any + Send>) -> !;

// What a hook is told of a panic. (Not where it was: docs/known-gaps.md.)
#[std]
#[lisp = "panic-hook-info"]
pub struct PanicHookInfo<'a>;

implement!(Debug, Display for PanicHookInfo<'_>);

impl PanicHookInfo<'_> {
    #[lisp = "panic-carried"]
    pub fn payload(&self) -> &(dyn Any + Send);
    pub fn payload_as_str(&self) -> Option<&str> {
        match self.payload().downcast_ref::<&str>() {
            Some(text) => Some(text),
            None => self.payload().downcast_ref::<String>().map(|text| text.as_str()),
        }
    }
}

#[std]
#[lisp = "set-panic-hook"]
pub fn set_hook(hook: Box<dyn Fn(&PanicHookInfo<'_>) + Sync + Send + 'static>);
#[std]
#[lisp = "take-panic-hook"]
pub fn take_hook() -> Box<dyn Fn(&PanicHookInfo<'_>) + Sync + Send + 'static>;

// (What a panic left half done can be seen again through: nothing here asks,
// as nothing asks of a closure that `catch_unwind` is given.)
#[lisp]
pub trait UnwindSafe {}
#[lisp]
pub trait RefUnwindSafe {}

// Where a call is, to a function that is marked `#[track_caller]`.
#[lisp = "location"]
pub struct Location<'a>;

implement!(Debug, Display, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash for Location<'_>);

impl<'a> Location<'a> {
    #[track_caller]
    #[lisp = "called-from"]
    pub fn caller() -> &'static Location<'static>;
    #[lisp = "location-file"]
    pub fn file(&self) -> &'a str;
    #[lisp = "location-line"]
    pub fn line(&self) -> u32;
    #[lisp = "location-column"]
    pub fn column(&self) -> u32;
}

unsupported! { type PanicInfo; }
