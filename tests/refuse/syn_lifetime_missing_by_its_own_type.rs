// A lifetime that has to be written is missed by the type that is meant,
// and not by another of its name: `wire::Frame` has one, and `film::Frame`
// has none.

mod wire {
    pub struct Frame<'b> {
        pub bytes: &'b [u8],
    }

    pub fn blank() -> Frame {
        Frame { bytes: &[] }
    }

    pub struct Burst {
        pub first: Frame,
    }
}

mod film {
    pub struct Frame {
        pub number: u32,
    }

    pub fn blank() -> Frame {
        Frame { number: 0 }
    }

    pub struct Reel {
        pub first: Frame,
    }
}

// brought in by name, from the module that it is in
mod splice {
    use crate::wire::Frame;

    pub fn join(one: &[u8], other: &[u8]) -> Frame {
        Frame { bytes: if one.is_empty() { other } else { one } }
    }
}

// by its path, and under another name
mod cutting_room {
    use crate::wire::Frame as Strip;

    pub fn first(reel: &[u8], spare: &[u8]) -> super::wire::Frame {
        super::wire::Frame { bytes: if reel.is_empty() { spare } else { reel } }
    }

    pub fn last(reel: &[u8], spare: &[u8]) -> Strip {
        Strip { bytes: if spare.is_empty() { reel } else { spare } }
    }

    pub fn number(one: &crate::film::Frame, other: &crate::film::Frame) -> crate::film::Frame {
        crate::film::Frame { number: one.number + other.number }
    }
}

fn main() {
    // and what a block declares is what its name means in the block
    struct Reel<'r> {
        cans: &'r [u32],
    }

    fn open() -> Reel {
        Reel { cans: &[] }
    }

    println!("{} {}", wire::blank().bytes.len(), film::blank().number);
    println!("{}", splice::join(&[1], &[2]).bytes.len());
    println!("{}", cutting_room::first(&[1], &[2]).bytes.len());
    println!("{}", cutting_room::last(&[1], &[2]).bytes.len());
    println!("{}", cutting_room::number(&film::blank(), &film::blank()).number);
    println!("{}", open().cans.len());
}
