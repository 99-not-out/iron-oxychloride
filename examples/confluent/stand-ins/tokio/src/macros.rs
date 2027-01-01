//! `select!`, `join!` and `pin!`.

use std::future::Future;
use std::pin::Pin;
use std::task::{Context, Poll};

/// Which of several futures was done first: this one, or one of those after it.
#[doc(hidden)]
pub enum First<A, B> {
    This(A),
    Later(B),
}

/// Futures in a row, `(one, (two, (three, ())))`, each of which may be left out.
#[doc(hidden)]
pub trait Race {
    type Output;
    fn race(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Self::Output>;
    fn runs(&self) -> bool;
}

#[doc(hidden)]
pub enum Nobody {}

impl Race for () {
    type Output = Nobody;

    fn race(self: Pin<&mut Self>, _cx: &mut Context<'_>) -> Poll<Nobody> {
        Poll::Pending
    }

    fn runs(&self) -> bool {
        false
    }
}

impl<F: Future, R: Race> Race for (Option<F>, R) {
    type Output = First<F::Output, R::Output>;

    fn race(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Self::Output> {
        // SAFETY: neither part is moved out of here before it is dropped.
        let (this, later) = unsafe {
            let both = self.get_unchecked_mut();
            (Pin::new_unchecked(&mut both.0), Pin::new_unchecked(&mut both.1))
        };
        if let Some(future) = this.as_pin_mut() {
            if let Poll::Ready(value) = future.poll(cx) {
                return Poll::Ready(First::This(value));
            }
        }
        later.race(cx).map(First::Later)
    }

    fn runs(&self) -> bool {
        self.0.is_some() || self.1.runs()
    }
}

#[doc(hidden)]
pub async fn first_of<R: Race>(futures: R) -> R::Output {
    assert!(futures.runs(), "all branches are disabled and there is no else branch");
    let mut futures = std::pin::pin!(futures);
    std::future::poll_fn(|cx| futures.as_mut().race(cx)).await
}

/// Waits for the first of several futures to be done, drops the others, and goes
/// on with the branch of the one. They are asked in the order they are written
/// in, whether or not that says `biased;`. A pattern has to fit whatever comes.
#[macro_export]
macro_rules! select {
    (biased; $($branches:tt)+) => { $crate::__select!(@read () $($branches)+) };
    ($($branches:tt)+) => { $crate::__select!(@read () $($branches)+) };
}

#[doc(hidden)]
#[macro_export]
macro_rules! __select {
    // each branch is read, and written again as (pattern, future, condition, body)
    (@read ($($read:tt)*)) => {
        match $crate::first_of($crate::__select!(@futures $($read)*)).await {
            first => $crate::__select!(@bodies first $($read)*),
        }
    };
    (@read ($($read:tt)*) $p:pat = $f:expr, if $c:expr => $b:block, $($rest:tt)*) => {
        $crate::__select!(@read ($($read)* ($p, $f, $c, $b)) $($rest)*)
    };
    (@read ($($read:tt)*) $p:pat = $f:expr, if $c:expr => $b:block $($rest:tt)*) => {
        $crate::__select!(@read ($($read)* ($p, $f, $c, $b)) $($rest)*)
    };
    (@read ($($read:tt)*) $p:pat = $f:expr, if $c:expr => $b:expr $(, $($rest:tt)*)?) => {
        $crate::__select!(@read ($($read)* ($p, $f, $c, $b)) $($($rest)*)?)
    };
    (@read ($($read:tt)*) $p:pat = $f:expr => $b:block, $($rest:tt)*) => {
        $crate::__select!(@read ($($read)* ($p, $f, true, $b)) $($rest)*)
    };
    (@read ($($read:tt)*) $p:pat = $f:expr => $b:block $($rest:tt)*) => {
        $crate::__select!(@read ($($read)* ($p, $f, true, $b)) $($rest)*)
    };
    (@read ($($read:tt)*) $p:pat = $f:expr => $b:expr $(, $($rest:tt)*)?) => {
        $crate::__select!(@read ($($read)* ($p, $f, true, $b)) $($($rest)*)?)
    };

    (@futures) => { () };
    (@futures ($p:pat, $f:expr, $c:expr, $b:expr) $($rest:tt)*) => {
        (if $c { Some($f) } else { None }, $crate::__select!(@futures $($rest)*))
    };

    (@bodies $first:ident) => { match $first {} };
    (@bodies $first:ident ($p:pat, $f:expr, $c:expr, $b:expr) $($rest:tt)*) => {
        match $first {
            $crate::First::This($p) => $b,
            $crate::First::Later(later) => $crate::__select!(@bodies later $($rest)*),
        }
    };
}

/// Waits for all of them, each going on as it can, and gives what each gave.
#[macro_export]
macro_rules! join {
    ($($future:expr),+ $(,)?) => {
        $crate::__join!(@next () $($future,)+)
    };
}

#[doc(hidden)]
#[macro_export]
macro_rules! __join {
    (@next ($($done:tt)*)) => { compile_error!("join! of nothing") };
    (@next () $($future:expr,)+) => {{
        let mut all = ($(Box::pin($crate::MaybeDone::of($future)),)+);
        std::future::poll_fn(|cx| $crate::__join!(@poll all cx $($future,)+)).await
    }};
    (@poll $all:ident $cx:ident $a:expr,) => {
        $crate::__join!(@of $all $cx 0)
    };
    (@poll $all:ident $cx:ident $a:expr, $b:expr,) => {
        $crate::__join!(@of $all $cx 0 1)
    };
    (@poll $all:ident $cx:ident $a:expr, $b:expr, $c:expr,) => {
        $crate::__join!(@of $all $cx 0 1 2)
    };
    (@poll $all:ident $cx:ident $a:expr, $b:expr, $c:expr, $d:expr,) => {
        $crate::__join!(@of $all $cx 0 1 2 3)
    };
    (@poll $all:ident $cx:ident $a:expr, $b:expr, $c:expr, $d:expr, $e:expr,) => {
        $crate::__join!(@of $all $cx 0 1 2 3 4)
    };
    (@of $all:ident $cx:ident $($n:tt)+) => {{
        let mut done = true;
        $(done &= $all.$n.as_mut().go_on($cx);)+
        if done {
            std::task::Poll::Ready(($($all.$n.as_mut().take(),)+))
        } else {
            std::task::Poll::Pending
        }
    }};
}

/// A future, and then what it gave.
#[doc(hidden)]
pub struct MaybeDone<F: Future> {
    future: Option<Pin<Box<F>>>,
    value: Option<F::Output>,
}

impl<F: Future> MaybeDone<F> {
    pub fn of(future: F) -> MaybeDone<F> {
        MaybeDone { future: Some(Box::pin(future)), value: None }
    }

    pub fn go_on(self: Pin<&mut Self>, cx: &mut Context<'_>) -> bool {
        // SAFETY: the future is in a box of its own, and the rest may be moved.
        let this = unsafe { self.get_unchecked_mut() };
        if let Some(future) = &mut this.future {
            match future.as_mut().poll(cx) {
                Poll::Pending => return false,
                Poll::Ready(value) => this.value = Some(value),
            }
            this.future = None;
        }
        true
    }

    pub fn take(self: Pin<&mut Self>) -> F::Output {
        // SAFETY: as above.
        unsafe { self.get_unchecked_mut() }.value.take().expect("it is done")
    }
}

/// Pins a future where it is: `pin!(future)`, or `pin! { let x = ..; }`.
#[macro_export]
macro_rules! pin {
    ($($name:ident),+ $(,)?) => { $(
        let mut $name = $name;
        #[allow(unused_mut)]
        let mut $name = unsafe { std::pin::Pin::new_unchecked(&mut $name) };
    )+ };
    ($(let $name:ident = $future:expr;)+) => { $(
        let $name = $future;
        $crate::pin!($name);
    )+ };
}
