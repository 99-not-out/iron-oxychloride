fn main() {
    let a = 2 + 2;
    assert_eq!(a, 4);
    println!("fine so far");
    assert_eq!(a, 5, "arithmetic is {}", "hard");
}
