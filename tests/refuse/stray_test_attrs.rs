// A #[test] on what is no function of its own is refused in any build. What is
// wrong with a test function itself is not looked at until the tests are built.

struct Loom {
    shafts: u8,
}

#[test]
enum Weave {
    Plain,
    Twill,
}

impl Loom {
    #[test]
    pub fn threaded(&self) -> bool {
        self.shafts > 1
    }

    fn treadles(&self) -> u8 {
        self.shafts + 2
    }
}

#[test]
static WARP: u8 = 40;

mod shed {
    #[test]
    pub type Pick = u16;

    // (left out with what it stands on: nothing is said of this one)
    #[cfg(feature = "jacquard")]
    #[test]
    pub struct Card;
}

// (a build that is not for testing never sees these two)
#[test]
fn takes_a_shuttle(shuttle: u8) -> u8 {
    shuttle
}

#[test]
#[should_panic]
fn snaps_a_thread() -> Result<(), String> {
    there_is_no_such_function()
}

fn main() {
    let loom = Loom { shafts: 4 };
    println!("{} shafts, {} treadles", loom.shafts, loom.treadles());
}
