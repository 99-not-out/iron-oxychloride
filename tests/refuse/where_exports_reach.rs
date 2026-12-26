// Where a macro that is exported can be called from, and by what name.

// What a macro is given is not the program's: the macro that is written
// here is thrown away with the rest, and the crate never has it.
macro_rules! jettison {
    ($($cargo:tt)*) => {};
}

jettison! {
    #[macro_export]
    macro_rules! ballast {
        () => {
            40
        };
    }
}

// A macro that is exported is the crate's by its path, and by its bare name
// only where the crate's own items are: not in a module, unless the module
// is where it can be seen from as any other macro is.
mod sail_locker {
    #[macro_export]
    macro_rules! storm_jib {
        () => {
            3
        };
    }

    pub fn bent() -> i32 {
        storm_jib!()
    }
}

mod foredeck {
    pub fn hoisted() -> i32 {
        storm_jib!() + crate::storm_jib!()
    }
}

// An exported macro that another macro wrote is not to be called by the
// crate's path, though its bare name will do from there on. Called by the
// path, it is called all the same, once that has been said: so what it
// writes is there for the rest of the program.
macro_rules! cut_from_the_bolt {
    () => {
        #[macro_export]
        macro_rules! trysail {
            () => {
                5
            };
        }

        #[macro_export]
        macro_rules! reef_points {
            () => {
                pub fn reefs() -> i32 {
                    2
                }
            };
        }
    };
}

cut_from_the_bolt!();

mod quarterdeck {
    crate::reef_points!();

    pub fn set() -> i32 {
        crate::trysail!() + reefs()
    }
}

fn main() {
    crate::trysail!();
    println!("{} {}", crate::ballast!(), storm_jib!() + trysail!());
    println!("{} {}", sail_locker::bent(), foredeck::hoisted() + quarterdeck::set());
}
