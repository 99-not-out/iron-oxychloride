// An array that `map` makes is as long as the one that it is made of, and a
// pattern can count on that.

#[derive(Debug, Clone, Copy, PartialEq)]
struct Berth(u8);

fn main() {
    let mut taken = Vec::new();
    let [first, second, last] = ["yawl", "tug", "brig"].map(|name| {
        taken.push(name.len());
        Berth(taken.len() as u8)
    });
    println!("{first:?} {second:?} {last:?} {taken:?}");

    let [low, .., high] = [1, 2, 3, 4].map(|depth| depth * 2);
    println!("{low} {high}");
    match [1, 2].map(|n| n * 2) {
        [2, n] => println!("two and {n}"),
        [n, _] => println!("{n}"),
    }
    if let [name, rest @ ..] = [7, 8, 9].map(|n| n.to_string()) {
        println!("{name} {rest:?}");
    }
    let [[a, b], [c, d]] = [1, 2].map(|n| [n, n * 10]);
    println!("{a} {b} {c} {d}");

    let berths = [3, 1, 2].map(Berth).map(|berth| Berth(berth.0 + 1));
    println!("{} {:?}", berths.len(), berths);
    println!("{}", berths == [Berth(4), Berth(2), Berth(3)]);
}
