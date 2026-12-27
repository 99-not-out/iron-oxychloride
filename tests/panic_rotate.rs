// A row can be turned by no more places than it has: to the right, here.

fn main() {
    let mut cogs = [1, 2, 3];
    cogs.rotate_right(3);
    println!("{:?}", cogs);
    let turns = cogs.len() + 1;
    cogs.rotate_right(turns);
    println!("{:?}", cogs);
}
