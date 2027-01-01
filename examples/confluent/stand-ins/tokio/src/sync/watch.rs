//! A value that one changes and others look at, and can wait for a change of.

use std::fmt;
use std::ops::Deref;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, RwLock, RwLockReadGuard};

use super::Notify;

pub mod error {
    use std::fmt;

    /// There is nobody to see it: here it is again.
    #[derive(Debug, Clone, PartialEq, Eq)]
    pub struct SendError<T>(pub T);

    impl<T> fmt::Display for SendError<T> {
        fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            f.write_str("channel closed")
        }
    }

    impl<T: fmt::Debug> std::error::Error for SendError<T> {}

    #[derive(Debug, Clone)]
    pub struct RecvError(pub(super) ());

    impl fmt::Display for RecvError {
        fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            f.write_str("channel closed")
        }
    }

    impl std::error::Error for RecvError {}
}

use error::{RecvError, SendError};

struct Watched<T> {
    value: RwLock<T>,
    version: AtomicUsize,
    senders: AtomicUsize,
    receivers: AtomicUsize,
    changed: Notify,
    left: Notify,
}

pub struct Sender<T> {
    watched: Arc<Watched<T>>,
}

pub struct Receiver<T> {
    watched: Arc<Watched<T>>,
    seen: usize,
}

/// The value, which does not change while this is there.
pub struct Ref<'a, T> {
    value: RwLockReadGuard<'a, T>,
    changed: bool,
}

impl<T> Ref<'_, T> {
    pub fn has_changed(&self) -> bool {
        self.changed
    }
}

impl<T> Deref for Ref<'_, T> {
    type Target = T;

    fn deref(&self) -> &T {
        &self.value
    }
}

impl<T: fmt::Debug> fmt::Debug for Ref<'_, T> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        (**self).fmt(f)
    }
}

pub fn channel<T>(value: T) -> (Sender<T>, Receiver<T>) {
    let sender = Sender::new(value);
    let receiver = sender.subscribe();
    (sender, receiver)
}

impl<T> Sender<T> {
    pub fn new(value: T) -> Sender<T> {
        Sender {
            watched: Arc::new(Watched {
                value: RwLock::new(value),
                version: AtomicUsize::new(0),
                senders: AtomicUsize::new(1),
                receivers: AtomicUsize::new(0),
                changed: Notify::new(),
                left: Notify::new(),
            }),
        }
    }

    pub fn subscribe(&self) -> Receiver<T> {
        self.watched.receivers.fetch_add(1, Ordering::SeqCst);
        Receiver { watched: self.watched.clone(), seen: self.watched.version.load(Ordering::SeqCst) }
    }

    pub fn send(&self, value: T) -> Result<(), SendError<T>> {
        if self.is_closed() {
            return Err(SendError(value));
        }
        self.send_replace(value);
        Ok(())
    }

    /// Changes it whether anybody looks or not, and gives what it was.
    pub fn send_replace(&self, value: T) -> T {
        let mut value = value;
        self.send_modify(|old| std::mem::swap(old, &mut value));
        value
    }

    pub fn send_modify(&self, modify: impl FnOnce(&mut T)) {
        self.send_if_modified(|value| {
            modify(value);
            true
        });
    }

    pub fn send_if_modified(&self, modify: impl FnOnce(&mut T) -> bool) -> bool {
        let modified = {
            let mut value = self.watched.value.write().unwrap();
            let modified = modify(&mut value);
            if modified {
                self.watched.version.fetch_add(1, Ordering::SeqCst);
            }
            modified
        };
        if modified {
            self.watched.changed.notify_waiters();
        }
        modified
    }

    pub fn borrow(&self) -> Ref<'_, T> {
        Ref { value: self.watched.value.read().unwrap(), changed: false }
    }

    pub fn receiver_count(&self) -> usize {
        self.watched.receivers.load(Ordering::SeqCst)
    }

    pub fn is_closed(&self) -> bool {
        self.receiver_count() == 0
    }

    /// Done when nobody looks any more.
    pub async fn closed(&self) {
        loop {
            let left = self.watched.left.notified();
            if self.is_closed() {
                return;
            }
            left.await;
        }
    }
}

impl<T> Clone for Sender<T> {
    fn clone(&self) -> Sender<T> {
        self.watched.senders.fetch_add(1, Ordering::SeqCst);
        Sender { watched: self.watched.clone() }
    }
}

impl<T> Drop for Sender<T> {
    fn drop(&mut self) {
        if self.watched.senders.fetch_sub(1, Ordering::SeqCst) == 1 {
            self.watched.changed.notify_waiters();
        }
    }
}

impl<T> Receiver<T> {
    fn version(&self) -> usize {
        self.watched.version.load(Ordering::SeqCst)
    }

    fn alone(&self) -> bool {
        self.watched.senders.load(Ordering::SeqCst) == 0
    }

    pub fn borrow(&self) -> Ref<'_, T> {
        let value = self.watched.value.read().unwrap();
        Ref { value, changed: self.version() != self.seen }
    }

    pub fn borrow_and_update(&mut self) -> Ref<'_, T> {
        let value = self.watched.value.read().unwrap();
        // (it cannot change while the value is held)
        let version = self.watched.version.load(Ordering::SeqCst);
        let changed = version != self.seen;
        self.seen = version;
        Ref { value, changed }
    }

    pub fn has_changed(&self) -> Result<bool, RecvError> {
        if self.alone() { Err(RecvError(())) } else { Ok(self.version() != self.seen) }
    }

    pub fn mark_changed(&mut self) {
        self.seen = self.seen.wrapping_sub(1);
    }

    pub fn mark_unchanged(&mut self) {
        self.seen = self.version();
    }

    /// Waits for a value that was not seen yet.
    pub async fn changed(&mut self) -> Result<(), RecvError> {
        loop {
            let changed = self.watched.changed.notified();
            let version = self.version();
            if version != self.seen {
                self.seen = version;
                return Ok(());
            }
            if self.alone() {
                return Err(RecvError(()));
            }
            changed.await;
        }
    }

    /// Waits for a value that `fits`, which the one that is there may do.
    pub async fn wait_for(&mut self, mut fits: impl FnMut(&T) -> bool) -> Result<Ref<'_, T>, RecvError> {
        loop {
            let changed = self.watched.changed.notified();
            let alone = self.alone();
            let found = {
                let value = self.watched.value.read().unwrap();
                self.seen = self.watched.version.load(Ordering::SeqCst);
                fits(&value)
            };
            if found {
                break;
            }
            if alone {
                return Err(RecvError(()));
            }
            changed.await;
        }
        Ok(self.borrow())
    }

    pub fn same_channel(&self, other: &Receiver<T>) -> bool {
        Arc::ptr_eq(&self.watched, &other.watched)
    }
}

impl<T> Clone for Receiver<T> {
    fn clone(&self) -> Receiver<T> {
        self.watched.receivers.fetch_add(1, Ordering::SeqCst);
        Receiver { watched: self.watched.clone(), seen: self.seen }
    }
}

impl<T> Drop for Receiver<T> {
    fn drop(&mut self) {
        if self.watched.receivers.fetch_sub(1, Ordering::SeqCst) == 1 {
            self.watched.left.notify_waiters();
        }
    }
}

impl<T: fmt::Debug> fmt::Debug for Sender<T> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Sender").field("value", &*self.borrow()).finish_non_exhaustive()
    }
}

impl<T: fmt::Debug> fmt::Debug for Receiver<T> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Receiver").field("value", &*self.borrow()).finish_non_exhaustive()
    }
}
