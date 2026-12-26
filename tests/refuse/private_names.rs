// What is there, but may not be named from where it is written. Each function
// has one mistake in it, and so has each `use`.

mod belfry {
    pub struct Tenor {
        pub note: char,
        weight: u32,
    }

    impl Tenor {
        pub fn cast(note: char) -> Tenor {
            Tenor { note, weight: 600 }
        }
        fn forge() -> Tenor {
            Tenor { note: 'a', weight: 900 }
        }
        fn crack(&mut self) {
            self.weight -= 1;
        }
        const HEAVIEST: u32 = 1200;
    }

    pub struct Rope(u32, pub char);

    fn oil() -> u32 {
        3
    }

    pub(super) fn wind() -> u32 {
        Tenor::forge().weight + Tenor::HEAVIEST
    }

    const PEAL: u32 = 8;
    static CRACKED: bool = false;
    type Tally = u32;

    struct Louvre;
    struct Shutter {
        open: bool,
    }

    mod loft {
        pub fn sweep() -> u32 {
            1
        }
        pub(in crate::belfry) fn dust() -> u32 {
            2
        }
    }

    pub mod ringers {
        pub(super) fn roster() -> u32 {
            6
        }
        pub(self) fn rota() -> u32 {
            2
        }
        pub(in crate::belfry) fn tally() -> u32 {
            8
        }
        fn hidden() -> u32 {
            rota()
        }
        enum Rank {
            Novice,
        }
        trait Quiet {}
        pub fn band() -> u32 {
            // (a module may name what is private to the modules it is in)
            hidden() + super::oil() + super::loft::dust() + super::PEAL
        }
    }

    pub fn tidy() -> u32 {
        let shutter = Shutter { open: CRACKED };
        let count: Tally = loft::sweep() + loft::dust() + oil() + ringers::roster() + ringers::tally();
        count + u32::from(shutter.open)
    }
}

mod foundry {
    impl super::belfry::Tenor {
        fn tune(&self) -> char {
            self.note
        }
        pub fn ring(&self) -> char {
            self.tune()
        }
    }

    // (private to the module the `impl` is in, which this is)
    pub fn try_it(tenor: &crate::belfry::Tenor) -> char {
        tenor.tune()
    }
}

mod vestry {
    pub fn count() -> u32 {
        super::belfry::oil()
    }
    pub fn wound() -> u32 {
        crate::belfry::wind()
    }
}

fn a_private_function() -> u32 {
    belfry::oil()
}

fn a_private_module() -> u32 {
    belfry::loft::sweep()
}

fn a_private_constant() -> u32 {
    belfry::PEAL
}

fn a_private_static() -> bool {
    belfry::CRACKED
}

fn a_private_alias() -> belfry::Tally {
    0
}

fn only_for_the_module_above() -> u32 {
    belfry::ringers::roster()
}

fn only_for_itself() -> u32 {
    belfry::ringers::rota()
}

fn only_inside_the_belfry() -> u32 {
    belfry::ringers::tally()
}

fn a_private_unit_struct() {
    let _louvre = belfry::Louvre;
}

fn a_private_struct_in_a_signature(shutter: belfry::Shutter) {}

fn a_private_enum() {
    let _rank = belfry::ringers::Rank::Novice;
}

fn a_private_trait(quiet: &dyn belfry::ringers::Quiet) {}

fn a_constructor_with_something_private() -> belfry::Rope {
    belfry::Rope(3, 'x')
}

fn a_pattern_with_something_private(rope: belfry::Rope) -> char {
    let belfry::Rope(_, mark) = rope;
    mark
}

fn a_private_associated_function() -> belfry::Tenor {
    belfry::Tenor::forge()
}

fn a_private_associated_constant() -> u32 {
    belfry::Tenor::HEAVIEST
}

fn a_private_method(tenor: &mut belfry::Tenor) {
    tenor.crack()
}

fn a_method_private_to_another_module(tenor: &belfry::Tenor) -> char {
    tenor.tune()
}

fn a_private_field(tenor: &belfry::Tenor) -> u32 {
    tenor.weight
}

fn a_private_field_is_set(tenor: &mut belfry::Tenor) {
    tenor.weight = 2;
}

fn a_private_place(rope: &belfry::Rope) -> u32 {
    rope.0
}

use belfry::loft::sweep;
use belfry::oil;
use belfry::ringers::{band, hidden};

fn main() {
    let tenor = belfry::Tenor::cast('d');
    println!("{} {}", tenor.ring(), foundry::try_it(&tenor));
    println!("{} {}", belfry::tidy(), belfry::wind());
    println!("{}", vestry::count() + vestry::wound() + band());
}
