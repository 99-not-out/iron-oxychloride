//! A trait says what it says where it is declared: an impl whose parameters
//! have the names of other things there changes none of it.

mod harbour {
    use std::fmt::Debug;

    /// Why something did not work.
    pub trait Error: Debug {
        fn code(&self) -> u8 {
            1
        }
    }

    impl Error for u8 {
        fn code(&self) -> u8 {
            *self
        }
    }

    impl Error for String {}

    #[derive(Debug, Default, Clone, PartialEq)]
    pub struct Unit(pub u64, pub u64);

    pub const LIMIT: usize = 12;

    pub trait Crane {
        /// The name of the type is the name of the trait that it has to have.
        type Error: Error;

        fn fault(&self) -> Self::Error;

        fn unit(&self) -> Unit {
            let unit: Unit = Unit::default();
            Unit(unit.0 + 2, unit.1)
        }

        fn width(&self) -> usize {
            std::mem::size_of::<Unit>() + LIMIT
        }

        fn worst<E: Error>(&self, other: E) -> u8 {
            self.fault().code().max(other.code())
        }

        fn all(&self, others: &[Box<dyn Error>]) -> Vec<u8> {
            others
                .iter()
                .map(|e| e.code() + self.fault().code())
                .collect()
        }
    }

    pub trait Base {
        fn height(&self) -> u32 {
            4
        }
    }

    pub trait Tower: Base {
        const FLOORS: usize = LIMIT / 4;

        fn floors(&self) -> u32 {
            self.height() * Self::FLOORS as u32
        }
    }
}

mod works {
    use super::harbour::{self, Crane};

    /// `Error` and `Unit` are types of any kind here.
    pub struct Jib<Unit, Error> {
        pub load: Unit,
        pub fault: Error,
    }

    impl<Unit, Error> Crane for Jib<Unit, Error>
    where
        Error: harbour::Error + Clone,
    {
        type Error = Error;

        fn fault(&self) -> Error {
            self.fault.clone()
        }
    }

    pub struct Mast<Base, const LIMIT: usize>(pub [Base; LIMIT]);

    impl<Base, const LIMIT: usize> harbour::Base for Mast<Base, LIMIT> {
        fn height(&self) -> u32 {
            (self.0.len() * LIMIT) as u32
        }
    }

    impl<Base, const LIMIT: usize> harbour::Tower for Mast<Base, LIMIT> {}
}

use harbour::{Crane, Tower};
use works::{Jib, Mast};

fn main() {
    let jib = Jib {
        load: "timber",
        fault: 7u8,
    };
    println!("{:?} {}", jib.unit(), jib.width());
    println!("{} {}", jib.worst(3u8), jib.worst("slack".to_string()));
    println!("{:?}", jib.all(&[Box::new(1u8), Box::new(String::new())]));
    println!("{}", jib.load);

    let other = Jib {
        load: 2.5f32,
        fault: "frayed".to_string(),
    };
    println!("{:?} {} {}", other.unit(), other.width(), other.worst(9u8));
    println!("{:?} {}", other.fault(), other.load);

    println!(
        "{} {}",
        Mast(['a', 'b']).floors(),
        Mast([1u8, 2, 3]).floors()
    );
    println!("{}", <Mast<u8, 5> as Tower>::FLOORS);
}
