// unwrap on an integer that does not fit: the panic shows the error's Debug.
fn main() {
    let gauge: i32 = 300;
    println!("about to narrow {}", gauge);
    let narrow: u8 = gauge.try_into().unwrap();
    println!("never printed: {}", narrow);
}
