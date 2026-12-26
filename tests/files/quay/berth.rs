// (quay/berth.rs is `quay::berth`: its module `bollard` is in quay/berth/bollard.rs)

pub mod bollard;

pub const WIDTH: u32 = 30;

#[derive(Debug)]
pub struct Mooring {
    ship: String,
    lines: usize,
}

impl Mooring {
    pub fn new(ship: &str) -> Mooring {
        Mooring { ship: ship.to_string(), lines: 0 }
    }

    pub fn take_up(&mut self, lines: usize) {
        self.lines += lines.min(bollard::count());
    }

    pub fn ship(&self) -> &str {
        &self.ship
    }

    pub fn lines(&self) -> usize {
        self.lines
    }
}
