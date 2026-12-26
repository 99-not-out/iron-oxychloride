// (quay/mod.rs is the module `quay`: its own modules are looked for beside it)

pub mod berth;

use self::berth::Mooring;

const BERTHS: u32 = 4;

pub fn length() -> u32 {
    berth::WIDTH * BERTHS
}

pub fn describe(mooring: &Mooring) -> String {
    format!("{} lies at {} of {} bollards", mooring.ship(), mooring.lines(), berth::bollard::count())
}
