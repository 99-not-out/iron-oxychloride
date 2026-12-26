// A type of the program's own may have the name of one of the library's. Which of the
// two a path means is a matter of where the path is written.

use std::time::Duration;

mod galley {
    // (this module has a Duration of its own, and nothing here says `std::time`)
    #[derive(Debug, PartialEq)]
    pub struct Duration {
        pub watches: u32,
    }

    impl Duration {
        pub const ZERO: Duration = Duration { watches: 0 };

        pub fn from_secs(secs: u64) -> Duration {
            Duration { watches: (secs / 14_400) as u32 }
        }
    }

    pub fn a_day() -> Duration {
        Duration::from_secs(86_400)
    }

    pub fn no_time() -> Duration {
        Duration::ZERO
    }

    pub mod clock {
        // (in here it is the library's again)
        use std::time::Duration;

        pub fn a_watch() -> Duration {
            Duration::from_secs(14_400)
        }

        pub fn no_time() -> Duration {
            Duration::ZERO
        }
    }
}

struct Instant(u8);

impl Instant {
    fn now() -> Instant {
        Instant(7)
    }
}

mod bridge {
    // (the crate's own Instant is not in sight from in here)
    use std::time::Instant;

    pub fn under_way() -> bool {
        let cast_off = Instant::now();
        cast_off.elapsed().as_secs() < 60
    }
}

fn main() {
    println!("{:?}", galley::a_day());
    println!("{}", galley::no_time() == galley::Duration::ZERO);
    println!("{:?} {:?}", galley::clock::a_watch(), galley::clock::no_time());
    println!("{:?}", Duration::from_secs(90) + Duration::from_millis(500));
    println!("{}", Instant::now().0);
    println!("{}", bridge::under_way());
}
