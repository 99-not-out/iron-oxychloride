// A `&mut` to a `&` is no way to change what the `&` refers to.

fn load(hold: &mut Vec<u32>) {
    hold.push(1);
}

fn main() {
    let hold = vec![0];
    let mut lent = &hold;
    load(&mut lent);
}
