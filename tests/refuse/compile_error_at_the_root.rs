// compile_error! among the crate's own items, written there or by a macro
// that is called there. An item that would have stood in its place might
// have been what a name means, so of a name that nothing can be found for,
// in what is written in the crate itself, nothing is said: whatever kind of
// thing was looked for. The rest of what is wrong with the program is said
// as it always is: a macro that there is not, a function that may not be
// named from here, and a name that nothing can be found for in another
// module, where what a name means is known.

macro_rules! closed {
    ($why:literal) => {
        compile_error!($why);
    };
}

compile_error!("the harbour is closed");

closed!("and so is the lock");

mod pilots {
    fn roster() -> u32 {
        3
    }

    pub fn aboard() -> u32 {
        roster() + on_watch
    }
}

fn tide() -> u32 {
    ebb + self::flood + crate::slack
}

fn hands() -> u32 {
    pilots::roster()
}

fn berth() -> Berth {
    Berth { number: 4 }
}

fn moored<T: Fendered>(hull: T) -> T {
    hull
}

fn adrift() -> u32 {
    self.anchors
}

fn sounded() -> u32 {
    soundings::deep() + Chart::fathoms()
}

fn hailed(call: Option<u8>) -> u8 {
    match call {
        Ahoy(times) => times,
        _ => 0,
    }
}

// (what is generic is looked into for each type that it is used with)
fn stowed<T>(cargo: T) -> T {
    let hold = bilge;
    cargo
}

fn laden() -> i32 {
    stowed(1)
}

fn main() {
    let cargo = laden();
    let pilot = no_such_pilot!();
    let mate = std::no_such_mate!();
    println!("{} {} {}", pilot, tide(), hands() + pilots::aboard() + lead_line());
    let _ = (berth(), moored(mate), adrift(), sounded(), hailed(None), stowed(1));
}
