// SystemTime: the time by the clock, which is so long after UNIX_EPOCH, or before it.

use std::collections::HashSet;
use std::time::{Duration, SystemTime, SystemTimeError, UNIX_EPOCH};

#[derive(Debug, Clone, Copy, PartialEq, PartialOrd)]
struct Stamp {
    at: SystemTime,
    by: u8,
}

fn seed() -> u32 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap().subsec_nanos()
}

fn since(later: SystemTime, earlier: SystemTime) -> Result<Duration, SystemTimeError> {
    later.duration_since(earlier)
}

fn whole_seconds(a: SystemTime, b: SystemTime) -> Result<u64, Box<dyn std::error::Error>> {
    Ok(a.duration_since(b)?.as_secs())
}

fn main() {
    let launch = UNIX_EPOCH + Duration::from_secs(1_000_000_000);
    let later = launch + Duration::new(90, 500);
    println!("{:?}", launch);
    println!("{:#?}", later);
    println!("{:?} {:?}", later.duration_since(launch), since(launch, later).is_err());
    match launch.duration_since(later) {
        Ok(d) => println!("ok {:?}", d),
        Err(e) => println!("{} / {:?} / {:?}", e, e, e.duration()),
    }
    println!("{} {} {}", launch < later, launch == later - Duration::new(90, 500), later.max(launch) == later);

    let before = UNIX_EPOCH - Duration::from_secs(10);
    println!("{:?} {:?}", before, UNIX_EPOCH.duration_since(before));
    println!("{:?} {:?}", UNIX_EPOCH.duration_since(UNIX_EPOCH), launch.duration_since(launch).is_ok());
    println!("{:?} {:?}", launch.checked_add(Duration::from_secs(1)).is_some(), launch.checked_sub(Duration::MAX));
    let mut clock = launch;
    clock += Duration::from_millis(1500);
    clock -= Duration::from_millis(500);
    println!("{:?} {}", clock.duration_since(launch).unwrap(), SystemTime::UNIX_EPOCH == UNIX_EPOCH);

    let now = SystemTime::now();
    println!("{} {}", now > launch, now.duration_since(UNIX_EPOCH).unwrap().as_secs() > 1_700_000_000);
    println!("{} {}", now.elapsed().unwrap() < Duration::from_secs(60), seed() < 1_000_000_000);
    println!("{:?} {}", whole_seconds(later, launch), whole_seconds(launch, later).unwrap_err());

    let first = Stamp { at: launch, by: 1 };
    let second = Stamp { at: later, by: 0 };
    let copy = first;
    println!("{:?} {} {}", first, first < second, copy == first);
    let mut seen = HashSet::new();
    seen.insert(launch);
    seen.insert(later);
    seen.insert(UNIX_EPOCH + Duration::from_secs(1_000_000_000));
    let mut sorted: Vec<SystemTime> = seen.into_iter().collect();
    sorted.sort();
    println!("{} {:?}", sorted.len(), sorted[0] == launch);
    let std_path = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).is_ok();
    println!("{}", std_path);
}
