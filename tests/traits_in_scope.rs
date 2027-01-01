// Two traits may have a method, a function or a constant of one name, and a
// type may have both. Which is meant by the name alone is the one whose trait
// is in scope where the name is.

mod ashore {
    pub trait Report {
        const KIND: &'static str = "ashore";

        fn report(&self) -> String;
        fn blank() -> Self;

        fn twice(&self) -> String {
            format!("{} {} ({})", self.report(), self.report(), Self::KIND)
        }
    }

    impl Report for u32 {
        fn report(&self) -> String {
            format!("{self} on the quay")
        }

        fn blank() -> u32 {
            1
        }
    }

    pub fn told(n: u32) -> String {
        n.report() + " / " + &u32::blank().report()
    }
}

mod afloat {
    pub trait Report {
        const KIND: &'static str = "afloat";

        fn report(&self) -> String;
        fn blank() -> Self;

        fn thrice(&self) -> String {
            format!("{0} {0} {0} ({1})", self.report(), Self::KIND)
        }
    }

    impl Report for u32 {
        fn report(&self) -> String {
            format!("{self} at sea")
        }

        fn blank() -> u32 {
            2
        }
    }

    // (found at the first step of `boxed.report()`, where this trait counts)
    impl Report for Box<u32> {
        fn report(&self) -> String {
            format!("{self} in the hold")
        }

        fn blank() -> Box<u32> {
            Box::new(3)
        }
    }

    pub fn told(n: u32) -> String {
        n.report() + " / " + &u32::blank().report()
    }
}

macro_rules! reports {
    ($from:ident, $n:expr) => {{
        use $from::Report as _;
        format!("{} {} {}", $n.report(), u32::blank(), u32::KIND)
    }};
}

// A bound says which, and nothing has to be brought in for it.
fn by_a_bound<T: ashore::Report>(of: T) -> (String, String) {
    (of.report(), T::blank().report())
}

fn by_the_other<T>(of: T) -> (String, String, &'static str)
where
    T: afloat::Report,
{
    (of.report(), T::blank().report(), T::KIND)
}

fn through_an_object(of: &dyn Shown) -> String {
    of.shown()
}

trait Shown {
    fn shown(&self) -> String;
}

impl<T: Copy + Into<u64>> Shown for T {
    fn shown(&self) -> String {
        let n: u64 = (*self).into();
        format!("#{n}")
    }
}

// What a type has of its own comes before either.
struct Log(u32);

impl Log {
    fn report(&self) -> String {
        format!("log of {}", self.0)
    }
}

impl ashore::Report for Log {
    fn report(&self) -> String {
        "ashore's".to_string()
    }

    fn blank() -> Log {
        Log(0)
    }
}

impl afloat::Report for Log {
    fn report(&self) -> String {
        "afloat's".to_string()
    }

    fn blank() -> Log {
        Log(9)
    }
}

fn of_the_glob() -> (String, u32, &'static str, String) {
    use ashore::*;
    let blank = u32::blank;
    (7u32.report(), blank(), <u32>::KIND, Log::blank().report())
}

fn main() {
    println!("{}", ashore::told(4));
    println!("{}", afloat::told(4));
    println!("{} | {}", reports!(ashore, 5u32), reports!(afloat, 5u32));
    println!("{:?}", by_a_bound(6u32));
    println!("{:?}", by_the_other(6u32));
    println!("{:?}", of_the_glob());

    let boxed = Box::new(8u32);
    {
        use ashore::Report;
        println!("{} {}", boxed.report(), boxed.twice());
    }
    {
        use afloat::Report;
        println!("{} {}", boxed.report(), (*boxed).thrice());
        println!("{} {}", Log::blank().report(), Report::report(&Log(1)));
    }
    println!("{} {}", ashore::Report::report(&Log(2)), afloat::Report::report(&Log(2)));
    println!("{}", through_an_object(&3u8));
}
