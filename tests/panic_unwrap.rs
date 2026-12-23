fn find(xs: &[i32], target: i32) -> Option<usize> {
    xs.iter().position(|&x| x == target)
}

fn main() {
    let xs = [1, 2, 3];
    println!("found at {}", find(&xs, 2).unwrap());
    println!("found at {}", find(&xs, 9).unwrap());
    println!("never printed");
}
