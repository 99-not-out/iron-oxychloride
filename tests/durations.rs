// std::time: a Duration is a span of time, an Instant a moment to measure from.
use std::collections::HashMap;
use std::thread;
use std::time::{Duration, Instant};

fn pace(metres: u32, time: Duration) -> f64 {
    time.as_secs_f64() / (metres as f64 / 1000.0)
}

fn longest(laps: &[Duration]) -> Duration {
    laps.iter().copied().max().unwrap_or(Duration::ZERO)
}

fn start_of_day() -> Duration {
    Duration::from_secs(6 * 3_600)
}

fn stretch(total: &mut Duration, by: Duration) {
    *total += by;
    *total = *total + by / 2;
}

#[derive(Debug, Clone, Copy, PartialEq, PartialOrd, Default)]
struct Split {
    lap: u32,
    time: Duration,
}

fn main() {
    // made from whole units, read back in others
    let lap = Duration::from_millis(83_250);
    println!("{} {} {} {}", lap.as_secs(), lap.as_millis(), lap.as_micros(), lap.as_nanos());
    println!("{} {} {}", lap.subsec_millis(), lap.subsec_micros(), lap.subsec_nanos());
    println!("{} {}", lap.as_secs_f64(), lap.as_secs_f32());
    let odd = Duration::new(2, 1_500_000_000);
    println!("{:?} {} {}", odd, odd.as_secs(), odd.subsec_nanos());
    println!("{:?} {:?}", Duration::from_secs_f64(0.75), Duration::from_secs_f32(1.5));
    println!("{:?} {:?} {:?}", Duration::from_secs(90), Duration::from_micros(1_250), Duration::from_nanos(999));

    // {:?} picks the unit, and shows no more decimals than there are
    let spans = [
        Duration::ZERO,
        Duration::from_nanos(1),
        Duration::from_nanos(1_500),
        Duration::from_micros(2_000),
        Duration::from_millis(2_050),
        Duration::from_secs(3_600),
        Duration::new(1, 1),
        Duration::new(5, 120_000_000),
    ];
    for span in spans {
        print!("{:?}  ", span);
    }
    println!();
    println!(
        "{:.1?} {:.3?} {:.0?} {:.2?} {:.0?}",
        Duration::from_millis(1_250),
        Duration::from_micros(1_999),
        Duration::from_millis(2_500),
        Duration::from_nanos(15),
        Duration::from_millis(3_500)
    );
    println!(
        "[{:>10?}] [{:<10?}] [{:^10.1?}] [{:08.2?}]",
        Duration::from_millis(15),
        Duration::from_secs(2),
        Duration::from_micros(2_750),
        Duration::from_millis(1_005)
    );
    // just one of a unit is that unit, not a thousand of the one below
    println!("{:?} {:?} {:?}", Duration::from_secs(1), Duration::from_millis(1), Duration::from_micros(1));
    println!("{:?}", Some(Duration::from_millis(40)));
    println!("{:#?}", (Duration::from_secs(1), [Duration::from_nanos(7)]));

    // arithmetic and comparison
    let a = Duration::from_secs(5);
    let b = Duration::from_millis(1_500);
    println!("{:?} {:?} {:?} {:?} {:?}", a + b, a - b, b * 3, a / 4, 2 * b);
    // a Duration less itself is no time; what is left over when one is divided is lost
    let seven = Duration::from_nanos(7);
    println!("{:?} {:?} {:?} {:?}", a - a, seven / 2, seven.checked_div(2), seven.checked_div(0));
    let mut total = Duration::ZERO;
    for lap in [a, b, b] {
        total += lap;
    }
    total -= Duration::from_millis(500);
    total *= 2;
    total /= 3;
    println!("{:?} {} {} {}", total, a > b, a == Duration::from_millis(5_000), b.is_zero());
    println!("{:?} {:?}", b.checked_sub(a), a.checked_sub(b));
    println!("{:?} {:?}", b.saturating_sub(a), a.checked_add(b));
    println!("{:?} {:?}", a.mul_f64(1.5), b.div_f64(4.0));
    println!("{:?} {:?} {:?}", a.abs_diff(b), b.abs_diff(a), a.max(b));
    println!("{:?} {:?}", longest(&[b, a, b]), longest(&[]));
    println!("{:.2}", pace(400, lap));
    let mut laps = vec![a, b, Duration::from_secs(2)];
    laps.sort();
    println!("{:?} {:?}", laps, laps.iter().sum::<Duration>());
    println!("{:?} {:?}", Duration::default(), Duration::MAX);
    println!("{}", Duration::MAX.checked_add(Duration::from_nanos(1)).is_none());

    // what a closure is given can be told from what a Duration is added to or multiplied by
    let after = |extra| a + extra;
    let times = |count| b * count;
    let before = |margin| start_of_day() - margin;
    println!("{:?} {:?} {:?}", after(b), times(4), before(a));

    // seconds given as a float go to the nearest nanosecond
    println!(
        "{:?} {:?} {:?} {:?}",
        Duration::from_secs_f64(2.5e-10),
        Duration::from_secs_f64(0.5e-9),
        Duration::from_secs_f64(1e-9 * 2.5),
        Duration::from_secs_f64(-0.0)
    );
    println!("{:?} {:?}", Duration::from_secs_f32(0.1), Duration::from_secs_f32(16_777_216.0));
    println!("{:?} {:?}", Duration::from_millis(999).mul_f64(1.0005), Duration::from_nanos(3).div_f64(2.0));
    println!("{} {}", Duration::MAX.as_secs_f64(), Duration::from_nanos(1).as_secs_f64());
    println!("{} {}", Duration::from_nanos(1_000_000_001).as_secs_f32(), Duration::from_millis(250).as_secs_f32());

    // rounding for {:.N?} carries into the whole part; a sign can be asked for
    println!(
        "{:.3?} {:.2?} {:.12?} {:.0?}",
        Duration::from_nanos(999_999_600),
        Duration::from_nanos(999_995_000_000),
        Duration::from_millis(1_500),
        Duration::from_micros(999_500)
    );
    println!("{:+?} {:+.1?} [{:+8?}]", Duration::from_secs(3), Duration::from_millis(1_250), Duration::from_micros(5));
    println!(
        "[{:*^12?}] [{:->9.1?}] [{:3?}] [{:6?}]",
        Duration::from_millis(7),
        Duration::from_micros(1_500),
        Duration::from_secs(12_345),
        Duration::ZERO
    );

    // what would overflow, asked for carefully
    println!("{:?}", Duration::from_secs(1).checked_mul(u32::MAX).map(|d| d.as_secs()));
    println!("{:?} {:?}", Duration::MAX.checked_mul(2), Duration::from_secs(9).checked_div(0));
    println!("{:?} {:?}", Duration::from_secs(10).checked_div(4), Duration::from_nanos(1_000_000_002).checked_div(3));
    println!(
        "{} {:?}",
        Duration::MAX.saturating_add(Duration::from_secs(1)) == Duration::MAX,
        Duration::from_secs(1).saturating_add(Duration::from_millis(1))
    );
    println!("{:?} {}", Duration::new(u64::MAX, 999_999_999) == Duration::MAX, Duration::from_secs(u64::MAX).as_nanos());
    println!("{:?} {:?}", Duration::from_secs(3).min(Duration::from_secs(2)), Duration::from_secs(3).cmp(&Duration::from_secs(2)));

    // a Duration is a value like a number: a key, a field, something a `&mut` reaches
    let mut named: HashMap<Duration, &str> = HashMap::new();
    named.insert(Duration::from_millis(1_000), "a second");
    named.insert(Duration::from_secs(60), "a minute");
    println!("{:?} {:?}", named.get(&Duration::from_secs(1)), named.get(&Duration::from_secs(2)));
    let first = Split { lap: 1, time: Duration::from_millis(61_500) };
    let second = Split { time: Duration::from_secs(59), ..first };
    println!("{:?} {} {}", first, first > second, second == Split { lap: 1, time: Duration::from_millis(59_000) });
    println!("{:?}", Split::default());
    println!("{:#?}", second);
    let mut running = Duration::from_secs(10);
    stretch(&mut running, Duration::from_secs(3));
    println!("{:?}", running);
    let fastest = [first, second].iter().map(|split| split.time).min();
    println!("{:?} {:?}", fastest, fastest.map(|time| time.as_millis() as u64 / 1_000));

    // an Instant only means something next to another one
    let start = Instant::now();
    thread::sleep(Duration::from_millis(30));
    let waited = start.elapsed();
    let later = Instant::now();
    println!("{} {}", waited >= Duration::from_millis(30), waited < Duration::from_secs(20));
    println!("{} {}", later > start, later.duration_since(start) >= waited);
    println!("{}", later - start >= waited);
    let deadline = start + Duration::from_secs(60);
    println!("{} {}", deadline > later, deadline - Duration::from_secs(60) == start);
    println!("{}", start.checked_duration_since(later).is_none());
    println!("{:?} {:?}", start.checked_duration_since(start), start - start);
    println!("{:?}", start.saturating_duration_since(later));
    println!("{}", start.duration_since(later).is_zero());
    let mut mark = start;
    mark += Duration::from_millis(5);
    mark -= Duration::from_millis(5);
    println!("{}", mark == start);
    println!("{}", later.checked_duration_since(start).is_some());
    println!("{:?}", start.checked_add(Duration::from_secs(5)).map(|then| then - start));
    println!("{:?} {}", (start + Duration::from_millis(1_500)).duration_since(start), start.checked_sub(Duration::MAX).is_none());
    println!("{} {}", start.checked_add(Duration::MAX).is_none(), start.checked_sub(Duration::from_secs(1)).map_or(false, |before| before < start));
    let shown = format!("{:?}", start);
    println!("{}", shown.starts_with("Instant { tv_sec: ") && shown.contains(", tv_nsec: ") && shown.ends_with(" }"));
    let stamps = [later, start, deadline];
    println!("{} {}", stamps.iter().min() == Some(&start), stamps.iter().max() == Some(&deadline));
}
