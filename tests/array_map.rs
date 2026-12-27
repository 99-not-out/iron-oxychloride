// An array is made into another of the same length, an element at a time.

#[derive(Debug)]
struct Crate {
    weight: u32,
}

fn main() {
    let weights = [3, 1, 4];
    let doubled = weights.map(|w| w * 2);
    println!("{:?} {:?}", weights, doubled);

    // the elements are given away, each in its turn
    let labels = [String::from("oak"), String::from("elm")];
    let mut seen = Vec::new();
    let lengths = labels.map(|label| {
        seen.push(label.len());
        label + "!"
    });
    println!("{:?} {:?}", lengths, seen);

    // to another type, and with what is around it
    let floor = 2;
    let crates = [5u32, 1, 7].map(|weight| Crate { weight: weight + floor });
    let heavy: [bool; 3] = crates.map(|c| c.weight > 5);
    println!("{:?}", heavy);
    let pairs = [(1, 'a'), (2, 'b')].map(|(n, c)| format!("{c}{n}"));
    println!("{:?} {}", pairs, pairs.len());
    let none: [u8; 0] = [];
    println!("{:?}", none.map(|n| n + 1));
    let rows = [[1, 2], [3, 4]].map(|row| row.map(|cell| cell * cell));
    println!("{:?}", rows);
    fn shout(word: &str) -> String {
        word.to_uppercase()
    }
    println!("{:?}", ["ash", "yew"].map(shout));
}
