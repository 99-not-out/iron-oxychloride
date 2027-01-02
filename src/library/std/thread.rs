// std::thread

use crate::any::Any;
use crate::cell::{Cell, RefCell};
use crate::error::Error;
use crate::fmt::{Debug, Display};
use crate::hash::Hash;
use crate::io;
use crate::num::NonZero;
use crate::time::Duration;

#[lisp = "join-handle"]
pub struct JoinHandle<T>;
#[lisp = "scoped-join-handle"]
pub struct ScopedJoinHandle<'scope, T>;
#[lisp = "thread"]
pub struct Thread;
#[lisp = "thread-id"]
pub struct ThreadId;
#[lisp = "thread-builder"]
pub struct Builder;
#[lisp = "thread-scope"]
pub struct Scope<'scope, 'env>;
// (what `thread_local!` declares: the key to a thread's own)
#[lisp = "local-key"]
pub struct LocalKey<T>;

impl<T: 'static> LocalKey<T> {
    pub fn with<F, R>(&'static self, f: F) -> R
    where
        F: FnOnce(&T) -> R;
    // (what a thread has of its own is there for as long as anything of the
    // thread's runs, so this is never an Err)
    pub fn try_with<F, R>(&'static self, f: F) -> crate::result::Result<R, AccessError>
    where
        F: FnOnce(&T) -> R;
}
#[lisp = "access-error"]
pub struct AccessError;
implement!(Display, Debug, Clone, Copy, PartialEq, Eq, Error for AccessError);

// What a Cell or a RefCell is asked can be asked of the key to a thread's own.
impl<T: 'static> LocalKey<Cell<T>> {
    pub fn set(&'static self, value: T);
    pub fn get(&'static self) -> T
    where
        T: Copy;
    pub fn take(&'static self) -> T
    where
        T: Default;
    pub fn replace(&'static self, value: T) -> T;
}
impl<T: 'static> LocalKey<RefCell<T>> {
    pub fn with_borrow<F, R>(&'static self, f: F) -> R
    where
        F: FnOnce(&T) -> R;
    pub fn with_borrow_mut<F, R>(&'static self, f: F) -> R
    where
        F: FnOnce(&mut T) -> R;
    pub fn set(&'static self, value: T);
    pub fn take(&'static self) -> T
    where
        T: Default;
    pub fn replace(&'static self, value: T) -> T;
}

pub type Result<T> = crate::result::Result<T, Box<dyn Any + Send + 'static>>;

impl<T> JoinHandle<T> {
    #[lisp = "thread-join"]
    pub fn join(self) -> Result<T>;
    #[lisp = "thread-finished-p"]
    pub fn is_finished(&self) -> bool;
    #[lisp = "join-handle-thread"]
    pub fn thread(&self) -> &Thread;
}
impl<'scope, T> ScopedJoinHandle<'scope, T> {
    #[lisp = "thread-join"]
    pub fn join(self) -> Result<T>;
    #[lisp = "thread-finished-p"]
    pub fn is_finished(&self) -> bool;
    #[lisp = "join-handle-thread"]
    pub fn thread(&self) -> &Thread;
}
impl Thread {
    #[lisp = "rust-thread-id"]
    pub fn id(&self) -> ThreadId;
    pub fn name(&self) -> Option<&str>;
    #[lisp = "thread-unpark"]
    pub fn unpark(&self);
}
impl Builder {
    #[lisp = "make-thread-builder"]
    pub fn new() -> Builder;
    #[lisp = "thread-builder-named"]
    pub fn name(self, name: String) -> Builder;
    pub fn stack_size(self, bytes: usize) -> Builder;
    #[lisp = "thread-builder-spawn"]
    pub fn spawn<F, T>(self, f: F) -> io::Result<JoinHandle<T>>
    where
        F: FnOnce() -> T + Send + 'static,
        T: Send + 'static;
}
impl<'scope, 'env> Scope<'scope, 'env> {
    #[lisp = "scope-spawn"]
    pub fn spawn<F, T>(&'scope self, f: F) -> ScopedJoinHandle<'scope, T>
    where
        F: FnOnce() -> T + Send + 'scope,
        T: Send + 'scope;
}

implement!(Debug, Clone for Thread);
implement!(Debug, Clone, Copy, PartialEq, Eq, Hash for ThreadId);
implement!(Debug for Builder, Scope);
whatever!(Debug whatever JoinHandle);
whatever!(Debug whatever ScopedJoinHandle);
whatever!(Debug whatever LocalKey);

#[lisp = "thread-spawn"]
pub fn spawn<F, T>(f: F) -> JoinHandle<T>
where
    F: FnOnce() -> T + Send + 'static,
    T: Send + 'static;
#[lisp = "call-with-thread-scope"]
pub fn scope<'env, F, T>(f: F) -> T
where
    F: for<'scope> FnOnce(&'scope Scope<'scope, 'env>) -> T;
#[lisp = "current-thread"]
pub fn current() -> Thread;
#[lisp = "thread-sleep"]
pub fn sleep(time: Duration);
#[lisp = "thread-yield"]
pub fn yield_now();
#[lisp = "thread-park"]
pub fn park();
#[lisp = "thread-park"]
pub fn park_timeout(time: Duration);
#[lisp = "thread-panicking"]
pub fn panicking() -> bool;

#[lisp = "thread-parallelism"]
pub fn available_parallelism() -> io::Result<NonZero<usize>>;

// (the names of old, with a number of milliseconds)
pub fn sleep_ms(time: u32) { sleep(Duration::from_millis(time as u64)) }
pub fn park_timeout_ms(time: u32) { park_timeout(Duration::from_millis(time as u64)) }
