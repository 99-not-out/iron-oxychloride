// One comparison cannot be compared with a third thing: `a < b < c` is not
// `a < b && b < c`, and it is nothing else either. That is said along with
// what the macros before it were found to have wrong.

macro_rules! rung {
    ($height:expr) => {
        $height + 1
    };
}

fn climbed() -> i32 {
    rung!(2, 3)
}

fn between(low: i32, at: i32, high: i32) -> bool {
    low < at < high
}

fn main() {
    println!("{} {}", climbed(), between(1, 2, 3));
}
