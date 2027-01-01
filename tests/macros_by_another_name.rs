// A `use` makes an item of a macro, by its own name or by another; and a
// path leads to the one in the module that it names, whoever else has one.

// (above their definitions)
fn across() -> i32 {
    port::mark!() * 10 + starboard::mark!()
}

mod port {
    macro_rules! mark {
        () => {
            1
        };
    }
    pub(crate) use mark;

    pub mod locker {
        macro_rules! mark {
            () => {
                30
            };
        }
        pub(crate) use mark;
    }

    pub fn both() -> i32 {
        mark!() + locker::mark!() + self::locker::mark!()
    }
}

mod starboard {
    macro_rules! _mark {
        () => {
            2
        };
    }
    pub(crate) use _mark as mark;

    pub fn theirs() -> i32 {
        mark!() + super::port::mark!() + crate::port::locker::mark!()
    }
}

// one that is written by a macro, and given its name by a `use` there
macro_rules! named {
    ($hidden:ident as $name:ident) => {
        #[macro_export]
        macro_rules! $hidden {
            ($of:ident) => {
                impl $of {
                    pub fn name(&self) -> &'static str {
                        stringify!($of)
                    }
                }
            };
        }
        pub use $hidden as $name;
    };
}

mod names {
    named!(_give_name as give_name);

    pub mod again {
        pub use super::give_name as name_it;
    }
}

use names::{again::name_it, give_name};

struct Sloop;
struct Ketch;
give_name! { Sloop }
name_it!(Ketch);

use std::println as say;

fn main() {
    say!("{}", across());
    say!("{} {}", port::both(), starboard::theirs());
    {
        use port::mark;
        say!("{}", mark!());
    }
    {
        use starboard::mark as sign;
        say!("{}", sign!());
    }
    say!("{} {}", Sloop.name(), Ketch.name());
}
