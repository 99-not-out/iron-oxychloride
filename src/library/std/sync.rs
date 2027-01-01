// std::sync: an Arc and its weak half, and the locks.

#[core] pub mod atomic;
pub mod mpsc;

use crate::borrow::Borrow;
use crate::error::Error;
use crate::ffi::CStr;
use crate::fmt::{Debug, Display};
use crate::hash::Hash;
use crate::mem;
use crate::ops::{Deref, DerefMut};
use crate::pin::Pin;
use crate::time::Duration;

#[alloc]
#[lisp = "arc"]
pub struct Arc<T: ?Sized>;
#[alloc]
#[lisp = "sync-weak"]
pub struct Weak<T: ?Sized>;
#[std]
#[lisp = "mutex"]
pub struct Mutex<T: ?Sized>;
#[std]
#[lisp = "mutex-guard"]
pub struct MutexGuard<'a, T: ?Sized>;
#[std]
#[lisp = "rw-lock"]
pub struct RwLock<T: ?Sized>;
#[std]
#[lisp = "rw-read-guard"]
pub struct RwLockReadGuard<'a, T: ?Sized>;
#[std]
#[lisp = "rw-write-guard"]
pub struct RwLockWriteGuard<'a, T: ?Sized>;
#[std]
#[lisp = "poison-error"]
pub struct PoisonError<T>;
// (Its two variants are not known here: docs/known-gaps.md.)
#[std]
#[lisp = "try-lock-error"]
pub enum TryLockError<T> {}
#[std]
#[lisp = "condvar"]
pub struct Condvar;
#[std]
#[lisp = "wait-timeout-result"]
pub struct WaitTimeoutResult;
#[std]
#[lisp = "barrier"]
pub struct Barrier;
#[std]
#[lisp = "barrier-wait-result"]
pub struct BarrierWaitResult;
#[std]
#[lisp = "once"]
pub struct Once;
#[std]
#[lisp = "once-lock"]
pub struct OnceLock<T>;
#[std]
#[lisp = "lazy-lock"]
pub struct LazyLock<T>;

// (the error has in it what the lock would have given)
#[std]
pub type LockResult<T> = Result<T, PoisonError<T>>;
#[std]
pub type TryLockResult<T> = Result<T, TryLockError<T>>;

// What a Mutex and an RwLock both have.
macro_rules! locking {
    ($name:ident) => {
        impl<T> $name<T> {
            #[lisp = "make-lock-cell"]
            pub fn new(value: T) -> $name<T>;
            #[lisp = "lock-into-inner"]
            pub fn into_inner(self) -> LockResult<T>;
        }
        impl<T: ?Sized> $name<T> {
            #[lisp = "lock-poisoned-p"]
            pub fn is_poisoned(&self) -> bool;
            pub fn clear_poison(&self);
            pub fn get_mut(&mut self) -> LockResult<&mut T>;
        }
    };
}
locking!(Mutex);
locking!(RwLock);

impl<T: ?Sized> Mutex<T> {
    #[lisp = "mutex-lock"]
    pub fn lock(&self) -> LockResult<MutexGuard<'_, T>>;
    pub fn try_lock(&self) -> TryLockResult<MutexGuard<'_, T>>;
}
impl<T: ?Sized> RwLock<T> {
    #[lisp = "rw-lock-read"]
    pub fn read(&self) -> LockResult<RwLockReadGuard<'_, T>>;
    #[lisp = "mutex-lock"]
    pub fn write(&self) -> LockResult<RwLockWriteGuard<'_, T>>;
    pub fn try_read(&self) -> TryLockResult<RwLockReadGuard<'_, T>>;
    pub fn try_write(&self) -> TryLockResult<RwLockWriteGuard<'_, T>>;
}

impl<T> PoisonError<T> {
    #[lisp = "held-error-value"]
    pub fn into_inner(self) -> T;
    #[lisp = "held-error-value"]
    pub fn get_ref(&self) -> &T;
    pub fn get_mut(&mut self) -> &mut T;
}

impl Condvar {
    #[lisp = "make-condvar"]
    pub fn new() -> Condvar;
    pub fn wait<'a, T>(&self, guard: MutexGuard<'a, T>) -> LockResult<MutexGuard<'a, T>>;
    pub fn wait_while<'a, T, F>(&self, guard: MutexGuard<'a, T>, condition: F)
        -> LockResult<MutexGuard<'a, T>>
    where
        F: FnMut(&mut T) -> bool;
    #[lisp = "condvar-wait-timeout"]
    pub fn wait_timeout<'a, T>(&self, guard: MutexGuard<'a, T>, most: Duration)
        -> LockResult<(MutexGuard<'a, T>, WaitTimeoutResult)>;
    pub fn notify_one(&self);
    pub fn notify_all(&self);
}
impl WaitTimeoutResult {
    pub fn timed_out(&self) -> bool;
}

impl Barrier {
    #[lisp = "make-barrier"]
    pub fn new(threads: usize) -> Barrier;
    #[lisp = "barrier-wait"]
    pub fn wait(&self) -> BarrierWaitResult;
}
impl BarrierWaitResult {
    pub fn is_leader(&self) -> bool;
}

counted!(Arc, Weak);
filled_once!(OnceLock);
made_when_looked_at!(LazyLock);

impl Once {
    #[lisp = "make-once"]
    pub fn new() -> Once;
    #[lisp = "once-call"]
    pub fn call_once<F: FnOnce()>(&self, f: F);
    #[lisp = "once-completed-p"]
    pub fn is_completed(&self) -> bool;
}

pointer!(Arc);
impl<T: ?Sized> Clone for Arc<T> {}
impl Default for Arc<str> {}
impl Default for Arc<CStr> {}
impl<T> Default for Arc<[T]> {}
holding!(Arc, Mutex, RwLock, OnceLock, LazyLock);
impl<T: ?Sized> From<Box<T>> for Arc<T> {}
impl<T: ?Sized> Deref for Arc<T> { type Target = T; }

impl<T: ?Sized> Debug for Weak<T> {}
impl<T: ?Sized> Clone for Weak<T> {}
impl<T> Default for Weak<T> {}

lifted!(Debug, Default of Mutex);
lifted!(Debug, Default of RwLock);
lifted!(Debug, Clone, PartialEq, Eq of OnceLock);
whatever!(Default whatever OnceLock);
lifted!(Debug, Default of LazyLock);
guarding!(MutexGuard, RwLockReadGuard, RwLockWriteGuard);
whatever!(Debug, Display whatever PoisonError);
whatever!(Debug, Display whatever TryLockError);
whatever!(Error whatever PoisonError);
whatever!(Error whatever TryLockError);
implement!(Debug, Default for Condvar, Once);
implement!(Debug for Barrier, BarrierWaitResult);
implement!(Debug, Clone, Copy, PartialEq, Eq for WaitTimeoutResult);

impl<T: ?Sized> Deref for MutexGuard<T> { type Target = T; }
impl<T: ?Sized> DerefMut for MutexGuard<T> {}
impl<T: ?Sized> Deref for RwLockReadGuard<T> { type Target = T; }
impl<T: ?Sized> Deref for RwLockWriteGuard<T> { type Target = T; }
impl<T: ?Sized> DerefMut for RwLockWriteGuard<T> {}
impl<T> Deref for LazyLock<T> { type Target = T; }
impl<T> DerefMut for LazyLock<T> {}

#[std] #[unsupported] pub const ONCE_INIT: ();
#[std] #[unsupported] pub struct OnceState;
