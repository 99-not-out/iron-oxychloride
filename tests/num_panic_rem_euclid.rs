// Sharing out by nought is a panic like any other, and the program ends as one
// that panicked does.

fn left_over(heap: i64, hands: i64) -> i64 {
    heap.rem_euclid(hands)
}

fn main() {
    println!("{}", left_over(-7, 3));
    println!("{}", left_over(-7, 0));
    println!("never printed");
}
