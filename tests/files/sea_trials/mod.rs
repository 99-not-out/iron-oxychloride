// (the module `sea_trials` of harbour.rs, which is part of the program when its tests are run)

use crate::quay::berth::{bollard, Mooring};

#[test]
fn every_line_finds_a_bollard() {
    let mut mooring = Mooring::new("Petrel");
    mooring.take_up(40);
    assert_eq!(mooring.lines(), bollard::count());
}

#[test]
fn the_yard_starts_idle() {
    assert!(crate::yard::idle());
}
