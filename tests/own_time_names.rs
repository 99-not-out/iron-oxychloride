// A program's own `Duration` and `Instant` are not the library's, whose names they hide.
use std::ops::Add;

#[derive(Debug, Clone, Copy, PartialEq)]
struct Duration {
    beats: u32,
}

impl Duration {
    const ZERO: Duration = Duration { beats: 0 };
    const MAX: Duration = Duration { beats: 64 };

    fn new(bars: u32, beats: u32) -> Duration {
        Duration { beats: bars * 4 + beats }
    }

    fn from_secs(secs: u32) -> Duration {
        Duration { beats: secs * 2 }
    }

    fn as_secs(&self) -> u32 {
        self.beats / 2
    }

    fn is_zero(&self) -> bool {
        self.beats == 0
    }
}

impl Add for Duration {
    type Output = Duration;

    fn add(self, other: Duration) -> Duration {
        Duration { beats: (self.beats + other.beats).min(Duration::MAX.beats) }
    }
}

#[derive(Debug, PartialEq, PartialOrd)]
enum Instant {
    Now,
    Bar(u8),
}

impl Instant {
    fn now() -> Instant {
        Instant::Now
    }

    fn elapsed(&self) -> Duration {
        match self {
            Instant::Now => Duration::ZERO,
            Instant::Bar(n) => Duration::new(*n as u32, 0),
        }
    }
}

fn main() {
    let phrase = Duration::from_secs(3) + Duration::ZERO;
    println!("{:?} {} {}", phrase, phrase.as_secs(), phrase.is_zero());
    println!("{:?} {:?}", Duration::new(2, 1), Duration::MAX + phrase);
    let mut total = Duration::ZERO;
    total = total + phrase + phrase;
    println!("{:?} {}", total, Duration::ZERO == Duration { beats: 0 });

    let cue = Instant::now();
    println!("{:?} {} {:?}", cue, cue < Instant::Bar(1), Instant::Bar(3).elapsed());

    // the library's are still there, by their full names
    let real = std::time::Duration::from_secs(3);
    println!("{:?} {} {:?}", real, real.as_millis(), std::time::Duration::ZERO);
    let wide: std::time::Duration = real * 2 + std::time::Duration::new(0, 500);
    println!("{:?} {}", wide, std::time::Duration::MAX > wide);
    let stamp = std::time::Instant::now();
    println!("{}", stamp.elapsed() < std::time::Duration::from_secs(60));
}
