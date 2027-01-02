// A constant of a type of the library's, where the type is `Self` or has been
// given another name.
use std::net::Ipv4Addr;
use std::time::{Duration, SystemTime};

struct Stamp(u64);

impl From<Stamp> for SystemTime {
    fn from(stamp: Stamp) -> Self {
        Self::UNIX_EPOCH + Duration::from_secs(stamp.0)
    }
}

trait Least {
    const LEAST: Self;
    fn least() -> Self;
}

impl Least for Duration {
    const LEAST: Self = Self::ZERO;
    fn least() -> Self {
        Self::ZERO
    }
}

impl Least for Ipv4Addr {
    const LEAST: Self = Self::UNSPECIFIED;
    fn least() -> Self {
        Self::LOCALHOST
    }
}

type Watch = Duration;

fn main() {
    let when: SystemTime = Stamp(90).into();
    println!("{:?}", when.duration_since(SystemTime::UNIX_EPOCH));
    println!("{:?} {:?}", Duration::least(), <Duration as Least>::LEAST);
    println!("{} {}", Ipv4Addr::least(), Ipv4Addr::LEAST);
    println!(
        "{:?}",
        Watch::MAX.saturating_add(Watch::ZERO) == Duration::MAX
    );
}
