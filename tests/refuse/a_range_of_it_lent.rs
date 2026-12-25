// Does not compile: a range of an array or of a slice is handed out by a
// method, `Index::index`, which is lent all of it, and not only the part
// that the range covers.

fn halves(threads: &mut [u32]) {
    let warp = &mut threads[..2];
    let weft = &mut threads[2..];
    warp[0] = weft[0];
}

fn changed_under_it() {
    let mut picks = [3u32, 5, 8];
    let head = &picks[..1];
    picks[2] = 13;
    println!("{:?}", head);
}

fn one_at_a_time() {
    let mut picks = [3u32, 5, 8];
    let first = &mut picks[0];
    let rest = &picks[1..];
    *first += rest[0];
}

fn handed_back() -> &'static [u32] {
    let picks = [3u32, 5, 8];
    &picks[1..]
}

fn handed_back_to_write<'a>(_loom: &'a u32) -> &'a mut [u32] {
    let mut picks = [3u32, 5, 8];
    &mut picks[..2]
}

fn outlived() {
    let tail;
    {
        let picks = [3u32, 5, 8];
        tail = &picks[1..];
    }
    println!("{:?}", tail);
}

fn main() {
    let mut threads = [1u32, 2, 3, 4];
    halves(&mut threads);
    changed_under_it();
    one_at_a_time();
    println!("{:?} {:?}", handed_back(), handed_back_to_write(&1));
    outlived();
}
