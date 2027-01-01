use std::cell::UnsafeCell;
use std::sync::{Arc, Condvar, Mutex, MutexGuard, PoisonError};

/// A key and its value, which is for some to read or for one to change.
pub struct Held<K, V> {
    pub key: K,
    value: UnsafeCell<V>,
    /// How many are reading it; or -1 while one may change it.
    holders: Mutex<isize>,
    let_go: Condvar,
}

// SAFETY: the value is come to through `get` and `get_mut` alone, and who calls
// those has been let in by `read` or by `write`.
unsafe impl<K: Send + Sync, V: Send + Sync> Sync for Held<K, V> {}

impl<K, V> Held<K, V> {
    pub fn new(key: K, value: V) -> Held<K, V> {
        Held { key, value: UnsafeCell::new(value), holders: Mutex::new(0), let_go: Condvar::new() }
    }

    fn holders(&self) -> MutexGuard<'_, isize> {
        self.holders.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Waits until HOLDERS is a number that will do.
    fn wait(&self, will_do: impl Fn(isize) -> bool) -> MutexGuard<'_, isize> {
        let mut holders = self.holders();
        while !will_do(*holders) {
            holders = self.let_go.wait(holders).unwrap_or_else(PoisonError::into_inner);
        }
        holders
    }

    pub fn read(&self) {
        *self.wait(|holders| holders >= 0) += 1;
    }

    pub fn write(&self) {
        *self.wait(|holders| holders == 0) = -1;
    }

    /// For one that `read` or `write` let in.
    pub fn leave(&self) {
        let mut holders = self.holders();
        *holders = (*holders - 1).max(0);
        if *holders == 0 {
            self.let_go.notify_all();
        }
    }

    /// SAFETY: the caller is between a `read` or a `write` and its `leave`.
    pub unsafe fn get(&self) -> &V {
        unsafe { &*self.value.get() }
    }

    /// SAFETY: the caller is between a `write` and its `leave`.
    #[allow(clippy::mut_from_ref)]
    pub unsafe fn get_mut(&self) -> &mut V {
        unsafe { &mut *self.value.get() }
    }
}

/// What is in HELD, once nobody else has it: it has been taken out of its map,
/// but may still be read.
pub fn last_of<K, V>(mut held: Arc<Held<K, V>>) -> Option<(K, V)> {
    loop {
        drop(held.wait(|holders| holders == 0));
        match Arc::try_unwrap(held) {
            Ok(held) => return Some((held.key, held.value.into_inner())),
            Err(shared) => held = shared,
        }
        std::thread::yield_now();
    }
}
