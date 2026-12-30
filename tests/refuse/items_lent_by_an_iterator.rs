// What is had from an iterator is lent by what the iterator goes through, and
// what is seen ahead of it by the iterator.
fn seen_ahead() {
    let depths = vec![4, 2];
    let mut ahead = depths.iter().peekable();
    let first = ahead.peek();
    ahead.next();
    println!("{first:?}");
}

fn found() {
    let mut depths = vec![4, 2];
    let found = depths.iter().find(|d| **d == 2);
    depths.clear();
    println!("{found:?}");
}

fn chained() {
    let mut depths = vec![4, 2];
    let more = [1];
    let all = more.iter().chain(&depths).skip(1);
    depths.clear();
    println!("{}", all.count());
}

fn zipped() {
    let kept;
    {
        let depths = vec![4, 2];
        kept = [1].iter().zip(depths.iter()).last();
    }
    println!("{kept:?}");
}

fn taken_by_reference() {
    let mut steps = 0..9;
    let two = steps.by_ref().take(2);
    steps.next();
    println!("{}", two.count());
}

fn main() {}
