// A value that is moved by a name which one macro handed to another: the
// name is where the second macro's `$name` is by then (see
// handed_on_twice.rs), and it is there that the move is said to be, and the
// use after it.

macro_rules! melted_down {
    ($scrap:tt) => {{
        let ingot = $scrap;
        let dross = $scrap;
        (ingot, dross)
    }};
}

macro_rules! charged {
    ($scrap:tt) => {
        melted_down!($scrap)
    };
}

fn main() {
    let bell = String::from("cracked");
    let (ingot, dross) = charged!(bell);
    println!("{} {}", ingot, dross);
}
