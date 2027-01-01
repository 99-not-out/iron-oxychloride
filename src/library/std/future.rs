// std::future: what is not there yet, and is polled until it is.

use crate::boxed::Box;
use crate::fmt::{self, Debug, Formatter};
use crate::marker::PhantomData;
use crate::ops::DerefMut;
use crate::pin::Pin;
use crate::task::{Context, Poll};

#[diagnostic::on_unimplemented(
    message = "`{Self}` is not a future",
    label = "`{Self}` is not a future"
)]
#[open]
pub trait Future {
    type Output;
    fn poll(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Self::Output>;
}

// what an `.await` makes the future of that it waits for
#[diagnostic::on_unimplemented(
    message = "`{Self}` is not a future",
    label = "`{Self}` is not a future"
)]
#[open]
pub trait IntoFuture {
    type Output;
    type IntoFuture: Future<Output = Self::Output>;
    fn into_future(self) -> Self::IntoFuture;
}

impl<F: Future> IntoFuture for F {
    type Output = F::Output;
    type IntoFuture = F;
    fn into_future(self) -> F { self }
}

impl<F: ?Sized + Future + Unpin> Future for &mut F {
    type Output = F::Output;
    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<F::Output> {
        Pin::new(&mut **self).poll(cx)
    }
}
#[alloc]
impl<F: ?Sized + Future + Unpin> Future for Box<F> {
    type Output = F::Output;
    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<F::Output> {
        Pin::new(&mut **self).poll(cx)
    }
}
impl<P: DerefMut> Future for Pin<P>
where
    P::Target: Future,
{
    type Output = <P::Target as Future>::Output;
    fn poll(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Self::Output> {
        self.as_deref_mut().poll(cx)
    }
}

#[derive(Debug, Clone)]
pub struct Ready<T>(Option<T>);
pub fn ready<T>(value: T) -> Ready<T> { Ready(Some(value)) }
impl<T> Ready<T> {
    pub fn into_inner(self) -> T { self.0.expect("Called `into_inner()` on `Ready` after completion") }
}
impl<T> Future for Ready<T> {
    type Output = T;
    fn poll(mut self: Pin<&mut Self>, _cx: &mut Context<'_>) -> Poll<T> {
        Poll::Ready(self.0.take().expect("`Ready` polled after completion"))
    }
}

pub struct Pending<T>(PhantomData<T>);
pub fn pending<T>() -> Pending<T> { Pending(PhantomData) }
impl<T> Clone for Pending<T> { fn clone(&self) -> Pending<T> { pending() } }
impl<T> Debug for Pending<T> {
    fn fmt(&self, f: &mut Formatter<'_>) -> fmt::Result { f.write_str("Pending") }
}
impl<T> Future for Pending<T> {
    type Output = T;
    fn poll(self: Pin<&mut Self>, _cx: &mut Context<'_>) -> Poll<T> { Poll::Pending }
}

pub struct PollFn<F>(F);
pub fn poll_fn<T, F: FnMut(&mut Context<'_>) -> Poll<T>>(asked: F) -> PollFn<F> { PollFn(asked) }
impl<T, F: FnMut(&mut Context<'_>) -> Poll<T>> Future for PollFn<F> {
    type Output = T;
    fn poll(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<T> {
        (unsafe { &mut self.get_unchecked_mut().0 })(cx)
    }
}

// what an `async` block is, and what an `async fn` returns: src/runtime/rt-async.lisp
#[lisp = "async-block"]
struct AsyncBlock<T>;
impl<T> AsyncBlock<T> {
    #[lisp = "async-block-resume"]
    fn resume(&mut self, cx: &mut Context<'_>) -> bool;
    #[lisp = "async-block-take"]
    fn take(&mut self) -> T;
}
impl<T> Future for AsyncBlock<T> {
    type Output = T;
    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<T> {
        if self.resume(cx) { Poll::Ready(self.take()) } else { Poll::Pending }
    }
}
