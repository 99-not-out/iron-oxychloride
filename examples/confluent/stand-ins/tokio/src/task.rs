//! Tasks: starting one, and waiting for what it gives.

use std::any::Any;
use std::fmt;
use std::future::Future;
use std::io;
use std::pin::Pin;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::task::{Context, Poll, Waker};

use crate::runtime::{Handle, Task};

#[track_caller]
pub fn spawn<F>(future: F) -> JoinHandle<F::Output>
where
    F: Future + Send + 'static,
    F::Output: Send + 'static,
{
    Handle::current().spawn(future)
}

#[track_caller]
pub fn spawn_blocking<F, R>(work: F) -> JoinHandle<R>
where
    F: FnOnce() -> R + Send + 'static,
    R: Send + 'static,
{
    Handle::current().spawn_blocking(work)
}

/// Lets the other tasks that were woken have their turn.
pub async fn yield_now() {
    let mut yielded = false;
    std::future::poll_fn(|cx| {
        if yielded {
            return Poll::Ready(());
        }
        yielded = true;
        cx.waker().wake_by_ref();
        Poll::Pending
    })
    .await
}

/// What tells a task from every other.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Id(pub(crate) u64);

impl Id {
    pub(crate) fn next() -> Id {
        static LAST: AtomicU64 = AtomicU64::new(0);
        Id(LAST.fetch_add(1, Ordering::SeqCst) + 1)
    }
}

impl fmt::Display for Id {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        self.0.fmt(f)
    }
}

/// Why a task gave nothing.
pub struct JoinError {
    id: Id,
    panic: Option<Mutex<Box<dyn Any + Send + 'static>>>,
}

impl JoinError {
    pub(crate) fn cancelled(id: Id) -> JoinError {
        JoinError { id, panic: None }
    }

    pub(crate) fn panicked(id: Id, reason: Box<dyn Any + Send + 'static>) -> JoinError {
        JoinError { id, panic: Some(Mutex::new(reason)) }
    }

    pub fn id(&self) -> Id {
        self.id
    }

    pub fn is_cancelled(&self) -> bool {
        self.panic.is_none()
    }

    pub fn is_panic(&self) -> bool {
        self.panic.is_some()
    }

    pub fn into_panic(self) -> Box<dyn Any + Send + 'static> {
        self.try_into_panic().expect("`JoinError` reason is not a panic.")
    }

    pub fn try_into_panic(self) -> Result<Box<dyn Any + Send + 'static>, JoinError> {
        match self.panic {
            Some(reason) => Ok(reason.into_inner().unwrap()),
            None => Err(JoinError::cancelled(self.id)),
        }
    }

    fn said(&self) -> Option<String> {
        let reason = self.panic.as_ref()?.lock().unwrap();
        match reason.downcast_ref::<String>() {
            Some(text) => Some(text.clone()),
            None => reason.downcast_ref::<&'static str>().map(|text| text.to_string()),
        }
    }
}

impl fmt::Display for JoinError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let id = self.id;
        match (self.is_panic(), self.said()) {
            (false, _) => write!(f, "task {id} was cancelled"),
            (true, Some(said)) => write!(f, "task {id} panicked with message {said:?}"),
            (true, None) => write!(f, "task {id} panicked"),
        }
    }
}

impl fmt::Debug for JoinError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let id = self.id;
        match (self.is_panic(), self.said()) {
            (false, _) => write!(f, "JoinError::Cancelled({id:?})"),
            (true, Some(said)) => write!(f, "JoinError::Panic({id:?}, {said:?}, ...)"),
            (true, None) => write!(f, "JoinError::Panic({id:?}, ...)"),
        }
    }
}

impl std::error::Error for JoinError {}

impl From<JoinError> for io::Error {
    fn from(error: JoinError) -> io::Error {
        io::Error::new(io::ErrorKind::Other, error.to_string())
    }
}

/// Where a task leaves what it gives.
pub(crate) struct Join<T> {
    pub(crate) id: Id,
    state: Mutex<Left<T>>,
}

struct Left<T> {
    result: Option<Result<T, JoinError>>,
    finished: bool,
    waiting: Option<Waker>,
}

impl<T> Join<T> {
    pub(crate) fn new() -> Join<T> {
        Join { id: Id::next(), state: Mutex::new(Left { result: None, finished: false, waiting: None }) }
    }

    pub(crate) fn finish(&self, result: Result<T, JoinError>) {
        let waiting = {
            let mut left = self.state.lock().unwrap();
            left.result = Some(result);
            left.finished = true;
            left.waiting.take()
        };
        if let Some(waker) = waiting {
            waker.wake();
        }
    }
}

/// Waits for a task. The task goes on when this is dropped.
pub struct JoinHandle<T> {
    join: Arc<Join<T>>,
    task: Option<Arc<Task>>,
}

impl<T> JoinHandle<T> {
    pub(crate) fn new(join: Arc<Join<T>>, task: Option<Arc<Task>>) -> JoinHandle<T> {
        JoinHandle { join, task }
    }

    /// Drops the task, where it waits. (What is blocking is not stopped.)
    pub fn abort(&self) {
        if let Some(task) = &self.task {
            task.abort();
        }
    }

    pub fn abort_handle(&self) -> AbortHandle {
        AbortHandle { task: self.task.clone() }
    }

    pub fn id(&self) -> Id {
        self.join.id
    }

    pub fn is_finished(&self) -> bool {
        self.join.state.lock().unwrap().finished
    }
}

impl<T> fmt::Debug for JoinHandle<T> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("JoinHandle").finish_non_exhaustive()
    }
}

impl<T> Future for JoinHandle<T> {
    type Output = Result<T, JoinError>;

    fn poll(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Self::Output> {
        let mut left = self.join.state.lock().unwrap();
        match left.result.take() {
            Some(result) => Poll::Ready(result),
            None if left.finished => panic!("JoinHandle polled after completion"),
            None => {
                left.waiting = Some(cx.waker().clone());
                Poll::Pending
            }
        }
    }
}

#[derive(Clone)]
pub struct AbortHandle {
    task: Option<Arc<Task>>,
}

impl AbortHandle {
    pub fn abort(&self) {
        if let Some(task) = &self.task {
            task.abort();
        }
    }
}
