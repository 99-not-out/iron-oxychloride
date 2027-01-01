//! Where in a row of entries the one with some hash is: places in the row,
//! each in the slot that its hash says or in the next one that was free.

const FREE: usize = usize::MAX;

#[derive(Clone, Default)]
pub struct Table {
    /// As many as a power of two, and never more than three in four taken.
    slots: Vec<usize>,
}

impl Table {
    /// The place that is taken by something of the hash HASH that IS_IT says
    /// is the one.
    pub fn find(&self, hash: u64, mut is_it: impl FnMut(usize) -> bool) -> Option<usize> {
        if self.slots.is_empty() {
            return None;
        }
        let mask = self.slots.len() - 1;
        let mut slot = spread(hash) & mask;
        loop {
            match self.slots[slot] {
                FREE => return None,
                place if is_it(place) => return Some(place),
                _ => slot = (slot + 1) & mask,
            }
        }
    }

    /// Notes the last of the entries that have HASHES, which is new.
    pub fn push(&mut self, hashes: impl ExactSizeIterator<Item = u64> + DoubleEndedIterator) {
        if hashes.len() * 4 > self.slots.len() * 3 {
            self.fill(hashes);
        } else {
            let place = hashes.len() - 1;
            if let Some(hash) = hashes.last() {
                self.put(hash, place);
            }
        }
    }

    /// Notes all the entries that have HASHES, and forgets what was noted.
    pub fn fill(&mut self, hashes: impl ExactSizeIterator<Item = u64>) {
        let size = (hashes.len() * 2).next_power_of_two().max(8);
        self.slots.clear();
        self.slots.resize(size, FREE);
        for (place, hash) in hashes.enumerate() {
            self.put(hash, place);
        }
    }

    pub fn clear(&mut self) {
        self.slots.clear();
    }

    fn put(&mut self, hash: u64, place: usize) {
        let mask = self.slots.len() - 1;
        let mut slot = spread(hash) & mask;
        while self.slots[slot] != FREE {
            slot = (slot + 1) & mask;
        }
        self.slots[slot] = place;
    }
}

/// (some hashers leave the low bits of a hash much alike)
fn spread(hash: u64) -> usize {
    (hash ^ hash >> 32 ^ hash >> 17) as usize
}
