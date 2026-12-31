use wreck::cargo::Gold;
use wreck::nowhere;
use wreck::{Chest, Key, Sinks};

struct Buoy;

struct Anchor;

impl Sinks for Anchor {
    fn sinks(&self) -> bool {
        true
    }
}

fn above() {
    wreck::decks::above();
    wreck::decks::below();
}

fn sunk() {
    wreck::sunk();
}

fn floated() {
    raft::float();
}

fn treasure() {
    let _ = wreck::Treasure { n: 1 };
}

fn plank(_: wreck::decks::Plank) {}

fn fields(chest: Chest) -> u32 {
    println!("{}", chest.lid);
    chest.lock
}

fn made() -> Key {
    Key(4)
}

fn methods(chest: &Chest) -> u32 {
    chest.pick()
}

fn bounds() -> usize {
    wreck::deepest(&[Anchor]) + wreck::deepest(&[Buoy])
}

fn main() {
    above();
    sunk();
    floated();
    treasure();
    fields(Chest::new());
    methods(&Chest::new());
    println!("{}", Chest::new().open(made()));
    println!("{}", bounds());
}
