// A slice that is not as long as the array it is asked to be: unwrapping that says so.

fn main() {
    let row = vec![4u16, 5, 6];
    let two: [u16; 2] = row[..2].try_into().unwrap();
    println!("{:?}", two);
    let four: [u16; 4] = row[..].try_into().unwrap();
    println!("{:?}", four);
}
