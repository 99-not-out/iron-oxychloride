//! Sleeping, and giving up on what takes too long.

use std::fmt;
use std::future::{Future, IntoFuture};
use std::io;
use std::ops::{Add, AddAssign, Sub, SubAssign};
use std::pin::Pin;
use std::task::{Context, Poll};

pub use std::time::Duration;

use crate::runtime::Handle;

/// What is as good as never.
const FAR: Duration = Duration::from_secs(60 * 60 * 24 * 365 * 30);

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Instant(std::time::Instant);

impl Instant {
    pub fn now() -> Instant {
        Instant(std::time::Instant::now())
    }

    pub fn from_std(time: std::time::Instant) -> Instant {
        Instant(time)
    }

    pub fn into_std(self) -> std::time::Instant {
        self.0
    }

    pub fn elapsed(&self) -> Duration {
        self.0.elapsed()
    }

    pub fn duration_since(&self, earlier: Instant) -> Duration {
        self.0.saturating_duration_since(earlier.0)
    }

    pub fn checked_duration_since(&self, earlier: Instant) -> Option<Duration> {
        self.0.checked_duration_since(earlier.0)
    }

    pub fn saturating_duration_since(&self, earlier: Instant) -> Duration {
        self.0.saturating_duration_since(earlier.0)
    }

    pub fn checked_add(&self, more: Duration) -> Option<Instant> {
        self.0.checked_add(more).map(Instant)
    }

    pub fn checked_sub(&self, less: Duration) -> Option<Instant> {
        self.0.checked_sub(less).map(Instant)
    }
}

impl fmt::Debug for Instant {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        self.0.fmt(f)
    }
}

impl From<std::time::Instant> for Instant {
    fn from(time: std::time::Instant) -> Instant {
        Instant(time)
    }
}

impl From<Instant> for std::time::Instant {
    fn from(time: Instant) -> std::time::Instant {
        time.0
    }
}

impl Add<Duration> for Instant {
    type Output = Instant;

    fn add(self, more: Duration) -> Instant {
        Instant(self.0 + more)
    }
}

impl AddAssign<Duration> for Instant {
    fn add_assign(&mut self, more: Duration) {
        *self = *self + more;
    }
}

impl Sub<Duration> for Instant {
    type Output = Instant;

    fn sub(self, less: Duration) -> Instant {
        Instant(self.0 - less)
    }
}

impl SubAssign<Duration> for Instant {
    fn sub_assign(&mut self, less: Duration) {
        *self = *self - less;
    }
}

impl Sub<Instant> for Instant {
    type Output = Duration;

    fn sub(self, earlier: Instant) -> Duration {
        self.duration_since(earlier)
    }
}

/// Is done when its time has come.
pub struct Sleep {
    until: Instant,
    runtime: Handle,
    alarm: Option<u64>,
}

#[track_caller]
pub fn sleep(time: Duration) -> Sleep {
    let now = Instant::now();
    sleep_until(now.checked_add(time).unwrap_or_else(|| now + FAR))
}

#[track_caller]
pub fn sleep_until(until: Instant) -> Sleep {
    Sleep { until, runtime: Handle::current(), alarm: None }
}

impl Sleep {
    pub fn deadline(&self) -> Instant {
        self.until
    }

    pub fn is_elapsed(&self) -> bool {
        self.until <= Instant::now()
    }

    pub fn reset(mut self: Pin<&mut Self>, until: Instant) {
        self.forget();
        self.until = until;
    }

    fn forget(&mut self) {
        if let Some(number) = self.alarm.take() {
            self.runtime.shared.clear_alarm((self.until.0, number));
        }
    }
}

impl Future for Sleep {
    type Output = ();

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<()> {
        if self.is_elapsed() {
            self.forget();
            return Poll::Ready(());
        }
        let number = self.runtime.shared.set_alarm(self.until.0, self.alarm, cx.waker());
        self.alarm = Some(number);
        Poll::Pending
    }
}

impl Drop for Sleep {
    fn drop(&mut self) {
        self.forget();
    }
}

pub mod error {
    use std::fmt;

    /// It took too long.
    #[derive(Debug, PartialEq, Eq)]
    pub struct Elapsed(pub(crate) ());

    impl fmt::Display for Elapsed {
        fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            f.write_str("deadline has elapsed")
        }
    }

    impl std::error::Error for Elapsed {}
}

impl From<error::Elapsed> for io::Error {
    fn from(_: error::Elapsed) -> io::Error {
        io::ErrorKind::TimedOut.into()
    }
}

/// What it waits for, or that it took too long.
pub struct Timeout<F> {
    future: F,
    sleep: Sleep,
}

#[track_caller]
pub fn timeout<F: IntoFuture>(time: Duration, future: F) -> Timeout<F::IntoFuture> {
    Timeout { future: future.into_future(), sleep: sleep(time) }
}

#[track_caller]
pub fn timeout_at<F: IntoFuture>(until: Instant, future: F) -> Timeout<F::IntoFuture> {
    Timeout { future: future.into_future(), sleep: sleep_until(until) }
}

impl<F: Future> Future for Timeout<F> {
    type Output = Result<F::Output, error::Elapsed>;

    fn poll(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Self::Output> {
        // SAFETY: neither of the two is moved out of here, or given to anybody
        // who could: they are where they are for as long as this is.
        let (future, sleep) = unsafe {
            let this = self.get_unchecked_mut();
            (Pin::new_unchecked(&mut this.future), Pin::new_unchecked(&mut this.sleep))
        };
        if let Poll::Ready(value) = future.poll(cx) {
            return Poll::Ready(Ok(value));
        }
        sleep.poll(cx).map(|()| Err(error::Elapsed(())))
    }
}
