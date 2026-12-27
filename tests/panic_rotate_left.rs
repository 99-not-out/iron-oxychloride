// A row can be turned by no more places than it has: to the left, here.

fn main() {
    let mut cogs = vec!['a', 'b'];
    cogs.rotate_left(2);
    println!("{:?}", cogs);
    cogs.rotate_left(3);
    println!("{:?}", cogs);
}
