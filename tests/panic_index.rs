fn main() {
    let v = vec![10, 20, 30];
    let mut total = 0;
    for i in 0..4 {
        total += v[i];
        println!("total {}", total);
    }
}
