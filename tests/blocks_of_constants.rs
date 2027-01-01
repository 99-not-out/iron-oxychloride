// What a constant's block declares: an impl there is everybody's, and a name
// is the block's own. Code that is written by a macro is often put in one.

use std::fmt;

trait Signal {
    const FLASHES: u8;

    fn name(&self) -> String;

    fn shown(&self) -> String {
        format!("{} x{}", self.name(), Self::FLASHES)
    }
}

struct Beacon;
struct Buoy {
    depth: u32,
}

const _: () = {
    const SHARED: u8 = 3;

    fn title(text: &str) -> String {
        format!("the {text}")
    }

    impl Signal for Beacon {
        const FLASHES: u8 = SHARED;

        fn name(&self) -> String {
            title("beacon")
        }
    }
};

// the same names again, and they are others
const _: () = {
    const SHARED: u8 = 5;

    fn title(text: &str) -> String {
        format!("a {text}")
    }

    struct Fathoms(u32);

    impl fmt::Display for Fathoms {
        fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
            write!(f, "{} fathoms", self.0)
        }
    }

    impl Signal for Buoy {
        const FLASHES: u8 = SHARED;

        fn name(&self) -> String {
            format!("{} in {}", title("buoy"), Fathoms(self.depth / 6))
        }
    }
};

macro_rules! marks {
    ($($name:ident = $flashes:literal;)*) => {
        $(
            pub struct $name;

            #[doc(hidden)]
            #[allow(non_upper_case_globals, unused_qualifications)]
            const _: () = {
                extern crate std as _std;

                #[automatically_derived]
                impl crate::Signal for $name {
                    const FLASHES: u8 = $flashes;

                    fn name(&self) -> String {
                        stringify!($name).to_lowercase()
                    }
                }

                impl _std::clone::Clone for $name {
                    fn clone(&self) -> Self {
                        $name
                    }
                }
            };
        )*
    };
}

mod marks {
    marks! {
        Cardinal = 9;
        Lateral = 1;
    }
}

// one whose value is used, and a static
const DEPTH: u32 = {
    const FEET: u32 = 42;

    const fn halved(n: u32) -> u32 {
        n / 2
    }

    halved(FEET)
};

static LEGEND: &str = {
    const WORD: &str = "chart";
    WORD
};

const _: u32 = DEPTH + 1;
const _: () = assert!(DEPTH == 21);

fn main() {
    println!("{}", Beacon.shown());
    println!("{}", Buoy { depth: 42 }.shown());
    println!("{}", marks::Cardinal.shown());
    println!("{}", marks::Lateral.clone().shown());
    println!("{DEPTH} {LEGEND}");

    // and in a function, more than one of them
    marks! {
        Wreck = 2;
        Shoal = 4;
    }
    const _: &str = "blank";
    const _: [u8; 2] = [1, 2];
    println!("{} {}", Wreck.shown(), Shoal.clone().shown());

    // nor is one of them in the way of another in a module of the function's
    mod lights {
        pub struct Red;
        pub struct White;
        const _: () = {
            impl Red {
                pub fn flash(&self) -> &'static str {
                    "red"
                }
            }
        };
        const _: () = {
            impl White {
                pub fn flash(&self) -> &'static str {
                    "white"
                }
            }
        };
    }
    println!("{} {}", lights::Red.flash(), lights::White.flash());
}
