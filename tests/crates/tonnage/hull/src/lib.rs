use plank::{weigh, Plank, Weighs};
use std::collections::HashMap;

pub use plank::Timber as Wood;

pub extern crate rope;
pub extern crate rope as cordage;

pub mod log;

/// What holds things for as long as it is there, and says so when it goes.
pub struct Hold<T, const DECKS: usize> {
    decks: [Vec<T>; DECKS],
    name: String,
}

impl<T: Weighs, const DECKS: usize> Hold<T, DECKS> {
    pub const DECKS: usize = DECKS;

    pub fn new(name: &str) -> Self {
        Hold {
            decks: std::array::from_fn(|_| Vec::new()),
            name: name.to_string(),
        }
    }

    pub fn stow(&mut self, thing: T) -> &mut Self {
        let deck = self.lightest();
        self.decks[deck].push(thing);
        self
    }

    fn lightest(&self) -> usize {
        (0..DECKS)
            .min_by_key(|&n| self.decks[n].weighs())
            .unwrap_or(0)
    }

    pub fn each_deck(&self) -> impl Iterator<Item = u32> + '_ {
        self.decks.iter().map(|deck| deck.weighs())
    }
}

impl<T, const DECKS: usize> Drop for Hold<T, DECKS> {
    fn drop(&mut self) {
        let things: usize = self.decks.iter().map(Vec::len).sum();
        println!("{} is emptied of {}", self.name, things);
    }
}

pub fn build(of: &[(Wood, u32)]) -> Result<Vec<Plank>, plank::TooLong> {
    of.iter()
        .map(|&(wood, length)| Plank::sawn(wood, length))
        .collect()
}

pub fn count(planks: &[Plank]) -> HashMap<Wood, usize> {
    let mut by = HashMap::new();
    for plank in planks {
        *by.entry(plank.of).or_default() += 1;
    }
    by
}

pub fn said(planks: &Vec<Plank>) -> String {
    weigh!(*planks)
}

/// Not the program's `Mast`.
#[derive(Debug, Default)]
pub struct Mast {
    pub height: f32,
}

pub fn coil_of(feet: u32) -> cordage::Coil {
    rope::coil!(feet)
}
