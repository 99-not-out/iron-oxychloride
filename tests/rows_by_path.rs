// What a slice has is found by the path of a slice, and handed over by it;
// and a trait of the program's that a Vec has itself comes before what the
// slice has that the Vec leads to.

trait Tally {
    fn first(&self) -> String;
    fn len(&self) -> i64;
    fn contains(&self, other: &str) -> bool;
    fn sort(&mut self);
}

impl Tally for Vec<u32> {
    fn first(&self) -> String {
        format!("first of {}", self.as_slice().len())
    }
    fn len(&self) -> i64 {
        -1
    }
    fn contains(&self, other: &str) -> bool {
        self.iter().any(|n| n.to_string() == other)
    }
    fn sort(&mut self) {
        self[..].sort();
        self.push(0);
    }
}

// one that the slice has: what is the slice's own comes first
trait Halves {
    fn first(&self) -> u8;
    fn halves(&self) -> (usize, usize);
}

impl<T> Halves for [T] {
    fn first(&self) -> u8 {
        8
    }
    fn halves(&self) -> (usize, usize) {
        (self.len() / 2, self.len() - self.len() / 2)
    }
}

fn main() {
    let rows = vec![vec![2, 1], vec![], vec![7]];
    println!("{:?}", rows.iter().map(Vec::as_slice).map(<[i32]>::len).collect::<Vec<_>>());
    println!("{:?}", rows.iter().map(|r| &r[..]).filter_map(<[i32]>::first).collect::<Vec<_>>());
    println!("{:?}", rows.iter().map(|r| &r[..]).map(<[_]>::is_empty).collect::<Vec<bool>>());
    println!("{:?}", rows.iter().map(|r| &r[..]).map(<[i32]>::to_vec).collect::<Vec<_>>());
    let sort: fn(&mut [i32]) = <[i32]>::sort;
    let mut v = vec![3, 1, 2];
    sort(&mut v);
    println!("{:?}", v);

    let mut v: Vec<u32> = vec![30, 10, 20];
    println!("{} {:?}", v.first(), v.as_slice().first());
    println!("{} {}", v.len(), Tally::len(&v));
    println!("{} {}", v.contains("10"), v.as_slice().contains(&10));
    v.sort();
    println!("{:?} {:?}", v, v.halves());
    println!("{:?} {}", v[..].first(), Halves::first(&v[..]));
    println!("{:?}", <[u32]>::first(&v));
}
