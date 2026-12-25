// One thing lent twice at once, where at least one of the loans is to write
// to it. Each function is a case of its own; those that Rust allows say so.

fn weigh(a: &mut Vec<u32>, b: &mut Vec<u32>) -> usize {
    a.len() + b.len()
}

fn stack(shelf: &mut Vec<u32>, at: usize) {
    shelf.push(at as u32);
}

fn both_to_write() {
    let mut kiln = vec![3u32, 1, 2];
    let front = &mut kiln;
    let back = &mut kiln;
    front.push(4);
    back.push(5);
}

fn read_then_write() {
    let mut shelf = vec![1u32, 2];
    let peek = &shelf;
    let poke = &mut shelf;
    poke.push(3);
    println!("{}", peek.len());
}

fn write_then_read() {
    let mut glaze = "ash".to_string();
    let brush = &mut glaze;
    let look = &glaze;
    brush.push('!');
    println!("{}", look);
}

// allowed: the first loan is not used again once the second is made
fn one_after_the_other() {
    let mut kiln = vec![3u32];
    let front = &mut kiln;
    front.push(4);
    let back = &mut kiln;
    back.push(5);
    let seen = &kiln;
    println!("{}", seen.len());
}

fn both_arguments() {
    let mut pots = vec![1u32];
    let n = weigh(&mut pots, &mut pots);
    println!("{}", n);
}

fn written_and_read_in_the_arguments() {
    let mut pots = vec![1u32];
    stack(&mut pots, pots.len());
}

// allowed: the length is read before the vector is lent
fn read_first_in_the_arguments() {
    let mut pots = vec![1u32];
    let n = pots.len();
    stack(&mut pots, n);
    println!("{:?}", pots);
}

fn in_a_pair() {
    let mut slip = 7u32;
    let pair = (&mut slip, &mut slip);
    *pair.0 += 1;
}

fn read_and_written_in_a_pair() {
    let mut slip = 7u32;
    let pair = (&slip, &mut slip);
    println!("{}", pair.0);
}

// allowed: any number of loans to read
fn read_twice() {
    let slip = 7u32;
    let pair = (&slip, &slip);
    let third = &slip;
    println!("{} {} {}", pair.0, pair.1, third);
}

fn main() {
    both_to_write();
    read_then_write();
    write_then_read();
    one_after_the_other();
    both_arguments();
    written_and_read_in_the_arguments();
    read_first_in_the_arguments();
    in_a_pair();
    read_and_written_in_a_pair();
    read_twice();
}
