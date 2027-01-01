// A name that two traits give a type, both of them in scope, says nothing.

mod ashore {
    pub trait Report {
        const KIND: u8;
        fn report(&self) -> u8;
        fn blank() -> Self;
    }

    impl Report for u8 {
        const KIND: u8 = 1;
        fn report(&self) -> u8 {
            *self
        }
        fn blank() -> u8 {
            1
        }
    }
}

mod afloat {
    pub trait Report {
        const KIND: u8;
        fn report(&self) -> u8;
        fn blank() -> Self;
    }

    impl Report for u8 {
        const KIND: u8 = 2;
        fn report(&self) -> u8 {
            *self
        }
        fn blank() -> u8 {
            2
        }
    }
}

use afloat::Report;
use ashore::Report as _;

fn by_a_method() -> u8 {
    5u8.report()
}

fn by_a_function() -> u8 {
    u8::blank()
}

fn by_a_constant() -> u8 {
    u8::KIND
}

fn by_two_bounds<T: Report + ashore::Report>(of: T) -> u8 {
    of.report()
}

fn by_the_parameter<T: Report + ashore::Report>() -> T {
    T::blank()
}

fn main() {
    println!("{} {} {}", by_a_method(), by_a_function(), by_a_constant());
    println!("{} {}", by_two_bounds(1u8), by_the_parameter::<u8>());
}
