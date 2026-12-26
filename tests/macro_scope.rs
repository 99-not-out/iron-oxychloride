// Where a macro can be called: from where it is defined, to the end of the
// block or of the module that it is defined in.

macro_rules! stamp {
    () => {
        "the first stamp"
    };
}

fn before() -> &'static str {
    stamp!()
}

// The same name again: from here on it is this one.
macro_rules! stamp {
    () => {
        "the second stamp"
    };
}

fn after() -> &'static str {
    stamp!()
}

// A macro that is exported is found by `crate::`, from above it too; and by
// its bare name where the crate begins.
fn early() -> u32 {
    crate::renewals!(2) + renewals!(1)
}

// A module knows the macros that were defined above it.
mod desk {
    pub fn greeting() -> &'static str {
        stamp!()
    }

    // It may have one of its own by the same name, which ends with the module.
    macro_rules! stamp {
        () => {
            "the desk's stamp"
        };
    }

    pub fn own() -> &'static str {
        stamp!()
    }

    macro_rules! overdue {
        ($days:expr) => {
            $days * 5
        };
    }

    pub fn fine(days: u32) -> u32 {
        overdue!(days)
    }

    pub mod stacks {
        // Further in, it is still the nearest one above.
        pub fn shelf_mark() -> &'static str {
            stamp!()
        }

        pub fn late(days: u32) -> u32 {
            overdue!(days) + 1
        }
    }
}

fn after_the_desk() -> &'static str {
    stamp!()
}

// #[macro_use] lets the macros of a module out into what follows it.
#[macro_use]
mod catalogue {
    macro_rules! shelf {
        ($floor:expr, $bay:expr) => {
            format!("{}-{:02}", $floor, $bay)
        };
    }

    pub fn first() -> String {
        shelf!(1, 1)
    }

    #[macro_use]
    pub mod rare {
        macro_rules! vault {
            () => {
                "the vault"
            };
        }
    }

    pub mod reading_room {
        macro_rules! hush {
            () => {
                "hush"
            };
        }

        pub fn sign() -> &'static str {
            hush!()
        }
    }
}

fn located() -> String {
    format!("{} {} {}", shelf!(2, 7), vault!(), catalogue::reading_room::sign())
}

mod loans {
    pub fn extended() -> u32 {
        crate::renewals!(3) + inner::twice()
    }

    pub mod inner {
        #[macro_export]
        macro_rules! renewals {
            ($times:expr) => {
                $times * 14
            };
        }

        pub fn twice() -> u32 {
            renewals!(2)
        }
    }
}

// `$crate` is the crate that the macro is defined in, wherever it is called.
pub const GRACE: u32 = 2;

pub fn rounded(days: u32) -> u32 {
    days / 7 * 7
}

#[macro_export]
macro_rules! due_in {
    ($days:expr) => {
        $crate::rounded($crate::renewals!(1) + $days) + $crate::GRACE
    };
}

mod reminders {
    pub fn first() -> u32 {
        crate::due_in!(10)
    }
}

fn main() {
    println!("{} / {}", before(), after());
    println!("{} / {} / {}", desk::greeting(), desk::own(), desk::stacks::shelf_mark());
    println!("{} {} {}", desk::fine(3), desk::stacks::late(3), after_the_desk());
    println!("{} {}", catalogue::first(), located());
    println!("{} {} {}", early(), loans::extended(), loans::inner::twice());
    println!("{} {} {}", due_in!(0), reminders::first(), stringify!($crate));

    // In a block: to the end of the block.
    {
        macro_rules! stamp {
            () => {
                "a stamp in a block"
            };
        }
        println!("{}", stamp!());
        {
            println!("{}", stamp!());
        }
    }
    println!("{}", stamp!());

    // A function that is written inside a block knows the block's macros.
    macro_rules! per_shelf {
        () => {
            30
        };
    }
    fn shelved(shelves: u32) -> u32 {
        shelves * per_shelf!()
    }
    println!("{}", shelved(4));

    // Each branch has its own.
    for wing in ["east", "west"] {
        let sign = if wing == "east" {
            macro_rules! door {
                () => {
                    "push"
                };
            }
            door!()
        } else {
            macro_rules! door {
                () => {
                    "pull"
                };
            }
            door!()
        };
        println!("{} {}", wing, sign);
    }

    // A macro may be defined again in the middle of things.
    macro_rules! copies {
        () => {
            1
        };
    }
    let one = copies!();
    macro_rules! copies {
        () => {
            2
        };
    }
    println!("{} {}", one, copies!());
}
