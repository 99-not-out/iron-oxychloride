// A type that would have no size is said with the names that mean nothing,
// those in the functions too: but not with what else is wrong in a function.

struct Pendulum {
    bob: Pendulum,
}

fn swing(by: Ratchet) -> u8 {
    escapement()
}

fn main() {
    let rate: Beats = 4;
    let weight: u8 = "heavy";
    println!("{} {} {}", rate, weight, swing(2));
}
