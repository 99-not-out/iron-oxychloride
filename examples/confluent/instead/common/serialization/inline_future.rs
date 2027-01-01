//! In place of the client's file of this name. That one keeps a future in a
//! buffer of 256 bytes if it fits there, and asks `size_of` whether it does;
//! under clrust a future has no size in bytes. This one keeps each in a box,
//! as that one does with what is too large for it.

use std::fmt;
use std::future::Future;
use std::pin::Pin;
use std::task::{Context, Poll};

#[must_use = "futures do nothing unless you `.await` or poll them"]
pub(crate) struct InlineFuture<'a, T>(Pin<Box<dyn Future<Output = T> + Send + 'a>>);

impl<'a, T> InlineFuture<'a, T> {
    pub(crate) fn new<F>(future: F) -> Self
    where
        F: Future<Output = T> + Send + 'a,
    {
        InlineFuture(Box::pin(future))
    }
}

impl<T> Future for InlineFuture<'_, T> {
    type Output = T;

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<T> {
        self.0.as_mut().poll(cx)
    }
}

impl<T> fmt::Debug for InlineFuture<'_, T> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("InlineFuture")
    }
}
