// std::task: what a future is polled with, and what the poll gives.

use crate::fmt::Debug;
use crate::sync::Arc;

// (of which Lisp knows nothing: what polls a future is Rust)
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
#[core]
pub enum Poll<T> {
    Ready(T),
    Pending,
}

impl<T> Poll<T> {
    pub fn map<U, F: FnOnce(T) -> U>(self, make: F) -> Poll<U> {
        match self {
            Poll::Ready(value) => Poll::Ready(make(value)),
            Poll::Pending => Poll::Pending,
        }
    }
    pub fn is_ready(&self) -> bool { matches!(*self, Poll::Ready(_)) }
    pub fn is_pending(&self) -> bool { !self.is_ready() }
}
impl<T, E> Poll<Result<T, E>> {
    pub fn map_ok<U, F: FnOnce(T) -> U>(self, make: F) -> Poll<Result<U, E>> {
        match self {
            Poll::Ready(value) => Poll::Ready(value.map(make)),
            Poll::Pending => Poll::Pending,
        }
    }
    pub fn map_err<U, F: FnOnce(E) -> U>(self, make: F) -> Poll<Result<T, U>> {
        match self {
            Poll::Ready(value) => Poll::Ready(value.map_err(make)),
            Poll::Pending => Poll::Pending,
        }
    }
}
impl<T> From<T> for Poll<T> {
    fn from(value: T) -> Poll<T> { Poll::Ready(value) }
}

// What is woken when a future can be polled again.
#[open]
#[alloc]
pub trait Wake {
    fn wake(self: Arc<Self>);
    fn wake_by_ref(self: &Arc<Self>) { self.clone().wake(); }
}

#[core] #[lisp = "waker"]
pub struct Waker;
#[core] #[lisp = "context"]
pub struct Context<'a>;

impl Waker {
    #[lisp = "waker-noop"]
    pub fn noop() -> &'static Waker;
    #[lisp = "waker-wake-up"]
    pub fn wake(self);
    #[lisp = "waker-wake-up-by-ref"]
    pub fn wake_by_ref(&self);
    #[lisp = "waker-will-wake"]
    pub fn will_wake(&self, other: &Waker) -> bool;
    #[lisp = "make-waker"]
    fn made<W, F: FnOnce(Arc<W>), G: Fn(&Arc<W>)>(woken: Arc<W>, wake: F, by_ref: G) -> Waker;
}
#[alloc]
impl<W: Wake + Send + Sync + 'static> From<Arc<W>> for Waker {
    fn from(woken: Arc<W>) -> Waker {
        Waker::made(woken, |woken: Arc<W>| woken.wake(), |woken: &Arc<W>| woken.wake_by_ref())
    }
}
implement!(Debug, Clone for Waker);

// (which has a waker in it, and nothing else)
impl<'a> Context<'a> {
    pub fn from_waker(waker: &'a Waker) -> Context<'a>;
    pub fn waker(&self) -> &'a Waker;
}
implement!(Debug for Context<'_>);

#[core] #[unsupported] pub struct RawWaker;
#[core] #[unsupported] pub struct RawWakerVTable;
