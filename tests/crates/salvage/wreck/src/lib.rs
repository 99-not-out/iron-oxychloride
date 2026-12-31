//! What another crate may not name, and what it may.

mod cargo {
    pub struct Gold(pub u32);
}

pub mod decks {
    pub(crate) fn below() {}

    pub fn above() {
        below()
    }
}

pub struct Chest {
    pub lid: bool,
    lock: u32,
}

pub struct Key(u32);

impl Chest {
    pub fn new() -> Chest {
        Chest {
            lid: true,
            lock: cargo::Gold(7).0,
        }
    }

    pub(crate) fn pick(&self) -> u32 {
        self.lock
    }

    pub fn open(&self, key: Key) -> bool {
        key.0 == self.pick()
    }
}

pub trait Sinks {
    fn sinks(&self) -> bool;
}

pub fn deepest<T: Sinks>(things: &[T]) -> usize {
    raft::float();
    things.iter().filter(|t| t.sinks()).count()
}

macro_rules! hidden {
    () => {
        1
    };
}

pub fn count() -> u32 {
    hidden!()
}
