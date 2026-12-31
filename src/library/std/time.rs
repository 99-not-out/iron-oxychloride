// std::time: a length of time, and a moment.

use crate::error::Error;
use crate::fmt::{Debug, Display};
use crate::hash::Hash;
use crate::iter::Sum;
use crate::ops::{Add, AddAssign, Div, DivAssign, Mul, MulAssign, Sub, SubAssign};

#[lisp = "duration"]
pub struct Duration;
#[lisp = "float-secs-error"]
pub struct TryFromFloatSecsError;
#[std]
#[lisp = "instant"]
pub struct Instant;
#[std]
#[lisp = "system-time"]
pub struct SystemTime;
#[std]
#[lisp = "system-time-error"]
pub struct SystemTimeError;

implement!(Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Hash for Duration);
implement!(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash for Instant, SystemTime);
implement!(Display, Debug, Clone for SystemTimeError);
implement!(Error for SystemTimeError);
implement!(Display, Debug, Clone, PartialEq, Eq, Error for TryFromFloatSecsError);

impl Duration {
    pub const ZERO: Duration;
    pub const MAX: Duration;

    #[lisp = "duration-new"]
    pub fn new(secs: u64, nanos: u32) -> Duration;
    pub fn from_secs(secs: u64) -> Duration;
    pub fn from_millis(millis: u64) -> Duration;
    pub fn from_micros(micros: u64) -> Duration;
    pub fn from_nanos(nanos: u64) -> Duration;
    #[lisp = "duration-from-float"]
    pub fn from_secs_f64(secs: f64) -> Duration;
    #[lisp = "duration-from-float"]
    pub fn from_secs_f32(secs: f32) -> Duration;

    // how many whole units; and how many past the last whole second
    pub fn as_secs(&self) -> u64;
    pub fn as_millis(&self) -> u128;
    pub fn as_micros(&self) -> u128;
    pub fn as_nanos(&self) -> u128;
    pub fn subsec_millis(&self) -> u32;
    pub fn subsec_micros(&self) -> u32;
    pub fn subsec_nanos(&self) -> u32;
    #[lisp = "duration-as-secs-f64"]
    pub fn as_secs_f64(&self) -> f64;
    #[lisp = "duration-as-secs-f32"]
    pub fn as_secs_f32(&self) -> f32;
    pub fn is_zero(&self) -> bool;

    #[lisp = "duration-checked-add"]
    pub fn checked_add(self, other: Duration) -> Option<Duration>;
    #[lisp = "duration-checked-sub"]
    pub fn checked_sub(self, other: Duration) -> Option<Duration>;
    #[lisp = "duration-checked-mul"]
    pub fn checked_mul(self, times: u32) -> Option<Duration>;
    #[lisp = "duration-checked-div"]
    pub fn checked_div(self, parts: u32) -> Option<Duration>;
    #[lisp = "duration-saturating-add"]
    pub fn saturating_add(self, other: Duration) -> Duration;
    #[lisp = "duration-saturating-sub"]
    pub fn saturating_sub(self, other: Duration) -> Duration;
    #[lisp = "duration-mul-f64"]
    pub fn mul_f64(self, times: f64) -> Duration;
    #[lisp = "duration-div-f64"]
    pub fn div_f64(self, parts: f64) -> Duration;
    pub fn abs_diff(self, other: Duration) -> Duration;

    pub fn from_mins(mins: u64) -> Duration { Duration::from_secs(mins * 60) }
    pub fn from_hours(hours: u64) -> Duration { Duration::from_secs(hours * 3600) }
    #[lisp = "duration-saturating-mul"]
    pub fn saturating_mul(self, times: u32) -> Duration;
    #[lisp = "duration-mul-f32"]
    pub fn mul_f32(self, times: f32) -> Duration;
    #[lisp = "duration-div-f32"]
    pub fn div_f32(self, parts: f32) -> Duration;
    pub fn div_duration_f64(self, other: Duration) -> f64 {
        self.as_nanos() as f64 / other.as_nanos() as f64
    }
    pub fn div_duration_f32(self, other: Duration) -> f32 {
        self.as_nanos() as f32 / other.as_nanos() as f32
    }
    #[lisp = "duration-try-from-float"]
    pub fn try_from_secs_f64(secs: f64) -> Result<Duration, TryFromFloatSecsError>;
    #[lisp = "duration-try-from-float"]
    pub fn try_from_secs_f32(secs: f32) -> Result<Duration, TryFromFloatSecsError>;
}

impl Instant {
    #[lisp = "instant-now"]
    pub fn now() -> Instant;
    #[lisp = "instant-elapsed"]
    pub fn elapsed(&self) -> Duration;
    #[lisp = "instant-since"]
    pub fn duration_since(&self, earlier: Instant) -> Duration;
    #[lisp = "instant-since"]
    pub fn saturating_duration_since(&self, earlier: Instant) -> Duration;
    #[lisp = "instant-checked-since"]
    pub fn checked_duration_since(&self, earlier: Instant) -> Option<Duration>;
    #[lisp = "instant-checked-add"]
    pub fn checked_add(&self, after: Duration) -> Option<Instant>;
    #[lisp = "instant-checked-sub"]
    pub fn checked_sub(&self, before: Duration) -> Option<Instant>;
}

impl SystemTime {
    // the start of the clock's count
    pub const UNIX_EPOCH: SystemTime;

    #[lisp = "system-time-now"]
    pub fn now() -> SystemTime;
    #[lisp = "system-time-since"]
    pub fn duration_since(&self, earlier: SystemTime) -> Result<Duration, SystemTimeError>;
    #[lisp = "system-time-elapsed"]
    pub fn elapsed(&self) -> Result<Duration, SystemTimeError>;
    #[lisp = "instant-checked-add"]
    pub fn checked_add(&self, after: Duration) -> Option<SystemTime>;
    #[lisp = "instant-checked-sub"]
    pub fn checked_sub(&self, before: Duration) -> Option<SystemTime>;
}
impl SystemTimeError {
    // how far the wrong way round the two were
    pub fn duration(&self) -> Duration;
}

impl Sum for Duration {}
impl Sum<&Duration> for Duration {}

impl Add for Duration { type Output = Duration; }
impl Sub for Duration { type Output = Duration; }
impl Mul<u32> for Duration { type Output = Duration; }
impl Mul<Duration> for u32 { type Output = Duration; }
impl Div<u32> for Duration { type Output = Duration; }
impl AddAssign for Duration {}
impl SubAssign for Duration {}
impl MulAssign<u32> for Duration {}
impl DivAssign<u32> for Duration {}

impl Add<Duration> for Instant { type Output = Instant; }
impl Sub<Duration> for Instant { type Output = Instant; }
impl Sub for Instant { type Output = Duration; }
impl AddAssign<Duration> for Instant {}
impl SubAssign<Duration> for Instant {}

impl Add<Duration> for SystemTime { type Output = SystemTime; }
impl Sub<Duration> for SystemTime { type Output = SystemTime; }
impl AddAssign<Duration> for SystemTime {}
impl SubAssign<Duration> for SystemTime {}

#[std]
pub const UNIX_EPOCH: SystemTime;
