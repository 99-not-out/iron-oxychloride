// The standard library is a crate of modules, as a program is. A path into
// it names what the module it goes through has, and a name with no `use` is
// one that the prelude has. Each function has one mistake in it, and so has
// each `use`.

use std::almanac::Tide;
use std::fs::HashSet;
use std::collections::hash_map::Shoal;
use std::fmt::{self, Scribe};
use core::fs::File;
use core::time::Instant;

fn a_type_of_another_module() -> usize {
    let hold: Vec<u8> = std::collections::Vec::new();
    hold.len()
}

fn a_function_after_one() -> u64 {
    std::collections::Duration::from_secs(3).as_secs()
}

fn a_crate_that_is_none(mut a: i32, mut b: i32) -> i32 {
    wrong::mem::swap(&mut a, &mut b);
    a
}

fn no_use_for_what_makes_one() -> usize {
    let chart: std::collections::BTreeMap<u8, u8> = BTreeMap::new();
    chart.len()
}

fn no_use_for_its_type(soundings: BTreeSet<u8>) -> usize {
    soundings.len()
}

fn no_use_for_a_type_of_time() -> u64 {
    Duration::from_secs(3).as_secs()
}

fn alloc_is_not_asked_for() -> usize {
    alloc::string::String::from("b").len()
}

fn no_such_function(mut a: i32, mut b: i32) -> i32 {
    std::mem::exchange(&mut a, &mut b);
    a
}

fn no_such_constant() -> f64 {
    std::f64::consts::RHO
}

fn what_core_has_not() -> u64 {
    core::time::SystemTime::now().elapsed().unwrap().as_secs()
}

fn a_trait_with_no_use<T: Display>(shown: T) -> T {
    shown
}

fn a_variant_with_no_use() {
    let _ = Ordering::Less;
}

fn a_module_with_no_use() -> u32 {
    cmp::max(1, 2)
}

fn a_type_that_a_module_has_not(tally: std::collections::Vec<u8>) -> usize {
    tally.len()
}

fn main() {
    let _: fmt::Result = Ok(());
}
