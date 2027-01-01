use std::any::Any;
use std::future::Future;
use std::panic::{self, AssertUnwindSafe, UnwindSafe};
use std::pin::{pin, Pin};
use std::task::{Context, Poll, Waker};

pub trait FutureExt: Future {
    /// What it gives, if it does when it is asked once; and nobody is told
    /// when it could have given something later.
    fn now_or_never(self) -> Option<Self::Output>
    where
        Self: Sized,
    {
        match pin!(self).poll(&mut Context::from_waker(Waker::noop())) {
            Poll::Ready(output) => Some(output),
            Poll::Pending => None,
        }
    }

    /// What it gives, or what it panicked with.
    fn catch_unwind(self) -> CatchUnwind<Self>
    where
        Self: Sized + UnwindSafe,
    {
        CatchUnwind { future: Box::pin(self) }
    }
}

impl<F: Future + ?Sized> FutureExt for F {}

pub struct CatchUnwind<F> {
    future: Pin<Box<F>>,
}

impl<F: Future> Future for CatchUnwind<F> {
    type Output = Result<F::Output, Box<dyn Any + Send>>;

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Self::Output> {
        let future = self.future.as_mut();
        match panic::catch_unwind(AssertUnwindSafe(|| future.poll(cx))) {
            Ok(Poll::Pending) => Poll::Pending,
            Ok(Poll::Ready(output)) => Poll::Ready(Ok(output)),
            Err(payload) => Poll::Ready(Err(payload)),
        }
    }
}

enum Slot<F: Future> {
    Waiting(Pin<Box<F>>),
    Done(Option<F::Output>),
}

pub struct JoinAll<F: Future> {
    slots: Vec<Slot<F>>,
}

// (each future is in a box of its own, and what it gave is only kept)
impl<F: Future> Unpin for JoinAll<F> {}

/// All of them at once: what each gives, in the order that they came in.
pub fn join_all<I>(futures: I) -> JoinAll<I::Item>
where
    I: IntoIterator,
    I::Item: Future,
{
    JoinAll { slots: futures.into_iter().map(|future| Slot::Waiting(Box::pin(future))).collect() }
}

impl<F: Future> Future for JoinAll<F> {
    type Output = Vec<F::Output>;

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Self::Output> {
        let mut waiting = false;
        for slot in self.slots.iter_mut() {
            if let Slot::Waiting(future) = slot {
                match future.as_mut().poll(cx) {
                    Poll::Ready(output) => *slot = Slot::Done(Some(output)),
                    Poll::Pending => waiting = true,
                }
            }
        }
        if waiting {
            return Poll::Pending;
        }
        let outputs = self.slots.iter_mut().map(|slot| match slot {
            Slot::Done(output) => output.take().expect("`JoinAll` polled after it was done"),
            Slot::Waiting(_) => unreachable!(),
        });
        Poll::Ready(outputs.collect())
    }
}
