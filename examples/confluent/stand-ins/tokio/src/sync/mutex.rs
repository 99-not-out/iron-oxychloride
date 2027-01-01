//! A lock that can be held across an `.await`, and is waited for with one.

use std::cell::UnsafeCell;
use std::fmt;
use std::ops::{Deref, DerefMut};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

use super::Notify;

pub struct Mutex<T> {
    locked: AtomicBool,
    freed: Notify,
    value: UnsafeCell<T>,
}

// SAFETY: whoever has the value has set `locked`, and is the only one who has.
unsafe impl<T: Send> Send for Mutex<T> {}
unsafe impl<T: Send> Sync for Mutex<T> {}

#[derive(Debug)]
pub struct TryLockError(());

impl fmt::Display for TryLockError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("operation would block")
    }
}

impl std::error::Error for TryLockError {}

pub struct MutexGuard<'a, T> {
    mutex: &'a Mutex<T>,
}

pub struct OwnedMutexGuard<T> {
    mutex: Arc<Mutex<T>>,
}

// SAFETY: a guard is the one reference there is to the value.
unsafe impl<T: Send + Sync> Sync for MutexGuard<'_, T> {}
unsafe impl<T: Send + Sync> Sync for OwnedMutexGuard<T> {}

impl<T> Mutex<T> {
    pub const fn const_new(value: T) -> Mutex<T> {
        Mutex { locked: AtomicBool::new(false), freed: Notify::const_new(), value: UnsafeCell::new(value) }
    }

    pub fn new(value: T) -> Mutex<T> {
        Mutex::const_new(value)
    }

    fn take(&self) -> bool {
        !self.locked.swap(true, Ordering::SeqCst)
    }

    fn free(&self) {
        self.locked.store(false, Ordering::SeqCst);
        self.freed.notify_one();
    }

    async fn taken(&self) {
        // (who is told that it is free and comes too late waits once more)
        while !self.take() {
            self.freed.notified().await;
        }
    }

    pub async fn lock(&self) -> MutexGuard<'_, T> {
        self.taken().await;
        MutexGuard { mutex: self }
    }

    pub async fn lock_owned(self: Arc<Self>) -> OwnedMutexGuard<T> {
        self.taken().await;
        OwnedMutexGuard { mutex: self }
    }

    pub fn try_lock(&self) -> Result<MutexGuard<'_, T>, TryLockError> {
        if self.take() { Ok(MutexGuard { mutex: self }) } else { Err(TryLockError(())) }
    }

    pub fn try_lock_owned(self: Arc<Self>) -> Result<OwnedMutexGuard<T>, TryLockError> {
        if self.take() { Ok(OwnedMutexGuard { mutex: self }) } else { Err(TryLockError(())) }
    }

    pub fn get_mut(&mut self) -> &mut T {
        self.value.get_mut()
    }

    pub fn into_inner(self) -> T {
        self.value.into_inner()
    }
}

impl<T: Default> Default for Mutex<T> {
    fn default() -> Mutex<T> {
        Mutex::new(T::default())
    }
}

impl<T: fmt::Debug> fmt::Debug for Mutex<T> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let mut shown = f.debug_struct("Mutex");
        match self.try_lock() {
            Ok(value) => shown.field("data", &*value),
            Err(_) => shown.field("data", &format_args!("<locked>")),
        };
        shown.finish()
    }
}

impl<T> Deref for MutexGuard<'_, T> {
    type Target = T;

    fn deref(&self) -> &T {
        // SAFETY: the lock is this guard's.
        unsafe { &*self.mutex.value.get() }
    }
}

impl<T> DerefMut for MutexGuard<'_, T> {
    fn deref_mut(&mut self) -> &mut T {
        // SAFETY: the lock is this guard's.
        unsafe { &mut *self.mutex.value.get() }
    }
}

impl<T> Drop for MutexGuard<'_, T> {
    fn drop(&mut self) {
        self.mutex.free();
    }
}

impl<T: fmt::Debug> fmt::Debug for MutexGuard<'_, T> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        (**self).fmt(f)
    }
}

impl<T> Deref for OwnedMutexGuard<T> {
    type Target = T;

    fn deref(&self) -> &T {
        // SAFETY: the lock is this guard's.
        unsafe { &*self.mutex.value.get() }
    }
}

impl<T> DerefMut for OwnedMutexGuard<T> {
    fn deref_mut(&mut self) -> &mut T {
        // SAFETY: the lock is this guard's.
        unsafe { &mut *self.mutex.value.get() }
    }
}

impl<T> Drop for OwnedMutexGuard<T> {
    fn drop(&mut self) {
        self.mutex.free();
    }
}
