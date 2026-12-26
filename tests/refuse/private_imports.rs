// What a `use` brings into a module is that module's own, unless the `use` is
// `pub`. Each line of `main` above the last three has one mistake in it, and so
// has `sweep`.

mod chart {
    pub fn fix() -> u8 {
        1
    }
    pub struct Buoy;
    pub const DEPTH: u8 = 9;
    pub mod tides {
        pub fn slack() -> u8 {
            2
        }
        pub fn spring() -> u8 {
            5
        }
    }
}

mod helm {
    use crate::chart::fix;
    use crate::chart::tides;
    use crate::chart::tides::*;
    use crate::chart::Buoy;
    use crate::chart::DEPTH as SOUNDING;
    pub use crate::chart::tides::spring as flood;
    pub(super) use crate::chart::fix as plot;

    pub fn steer() -> u8 {
        fix() + SOUNDING + tides::slack() + slack()
    }

    pub fn mark() -> Buoy {
        Buoy
    }

    pub mod wheel {
        pub(in crate::helm) use crate::chart::DEPTH as KEEL;

        pub fn turn() -> u8 {
            KEEL
        }
    }

    pub fn draught() -> u8 {
        wheel::KEEL
    }
}

mod lookout {
    use crate::helm::*;

    pub fn sweep() -> u8 {
        // (a glob hands on what is `pub`, and `flood` is; `fix` is not)
        flood() + fix()
    }
}

fn main() {
    println!("{}", helm::fix());
    let _b: helm::Buoy = helm::mark();
    println!("{}", helm::SOUNDING);
    println!("{}", helm::tides::slack());
    println!("{}", helm::slack());
    println!("{}", helm::wheel::KEEL);
    println!("{} {} {}", helm::steer(), helm::flood(), helm::plot());
    println!("{} {}", helm::draught(), helm::wheel::turn());
    println!("{}", lookout::sweep());
}
