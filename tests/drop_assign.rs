// Assignment to a pattern, where what is assigned over has to be dropped: each place
// drops what it held as its new value arrives, and a part that `_` or `..` leaves
// unassigned is dropped before any of the places is touched.
struct Flare(&'static str);

impl Drop for Flare {
    fn drop(&mut self) {
        println!("  {} burns out", self.0);
    }
}

struct Locker {
    upper: Flare,
    lower: Flare,
}

fn main() {
    let mut left = Flare("red");
    let mut right = Flare("green");

    println!("a swap drops nothing");
    (left, right) = (right, left);
    println!("{} {}", left.0, right.0);

    println!("two new ones: the old go, left before right");
    (left, right) = (Flare("white"), Flare("blue"));
    println!("{} {}", left.0, right.0);

    println!("one that is not wanted goes first");
    (left, _) = (Flare("amber"), Flare("violet"));
    println!("{}", left.0);
    (.., right) = (Flare("pink"), Flare("grey"), Flare("lime"));
    println!("{}", right.0);

    println!("into the fields of a struct, and out of one");
    let mut locker = Locker { upper: Flare("cyan"), lower: Flare("navy") };
    (locker.lower, locker.upper) = (Flare("teal"), Flare("plum"));
    println!("{} {}", locker.upper.0, locker.lower.0);
    Locker { upper: left, lower: _ } = Locker { upper: Flare("gold"), lower: Flare("rust") };
    println!("{}", left.0);
    Locker { lower: right, .. } = locker;
    println!("{}", right.0);

    println!("into a Vec");
    let mut rack = vec![Flare("one"), Flare("two")];
    [rack[1], rack[0]] = [Flare("three"), Flare("four")];
    println!("{} {}", rack[0].0, rack[1].0);

    println!("the end");
}
