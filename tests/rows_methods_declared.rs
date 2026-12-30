// Every method that a Vec, an array and a slice have of their own: called on
// each, on a reference to it, and with things in it that are dropped, cloned
// and compared by their own rules.

use std::cmp::Ordering;

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
struct Buoy {
    depth: u32,
    name: String,
}

impl Drop for Buoy {
    fn drop(&mut self) {
        println!("  - {}", self.name);
    }
}

fn buoy(depth: u32, name: &str) -> Buoy {
    Buoy { depth, name: name.to_string() }
}

// ordered by the last digit alone
#[derive(Debug, Clone, Copy)]
struct Tail(u32);

impl PartialEq for Tail {
    fn eq(&self, other: &Tail) -> bool {
        self.0 % 10 == other.0 % 10
    }
}
impl Eq for Tail {}
impl PartialOrd for Tail {
    fn partial_cmp(&self, other: &Tail) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for Tail {
    fn cmp(&self, other: &Tail) -> Ordering {
        (self.0 % 10).cmp(&(other.0 % 10))
    }
}

fn grown() {
    println!("grown");
    let mut v: Vec<i32> = Vec::new();
    println!("{} {}", v.len(), v.is_empty());
    v.push(4);
    v.push(9);
    v.insert(1, 7);
    v.insert(0, 1);
    println!("{:?} {:?}", v.pop(), v);
    println!("{} {:?}", v.remove(1), v);
    let mut more = vec![5, 5, 6, 6, 6, 5];
    v.append(&mut more);
    println!("{:?} {:?}", v, more);
    v.dedup();
    println!("{:?}", v);
    v.retain(|n| *n != 6);
    println!("{:?}", v);
    v.extend_from_slice(&[10, 11, 12]);
    v.extend_from_slice(&v.clone());
    println!("{:?}", v);
    println!("{} {:?}", v.swap_remove(2), v);
    let tail = v.split_off(5);
    println!("{:?} {:?}", v, tail);
    let middle: Vec<i32> = v.drain(1..3).collect();
    println!("{:?} {:?}", middle, v);
    v.drain(..1);
    println!("{:?}", v);
    v.resize(5, -1);
    println!("{:?}", v);
    v.resize(3, 0);
    v.truncate(2);
    v.truncate(20);
    println!("{:?}", v);
    println!("{:?} {:?}", v.drain(1..).collect::<Vec<_>>(), v.drain(..).count());
    v.reserve(10);
    println!("{}", v.capacity() >= 10);
    v.reserve_exact(20);
    println!("{}", v.capacity() >= 20);
    v.shrink_to(5);
    v.shrink_to_fit();
    v.push(3);
    println!("{:?} {}", v.as_slice(), v.len());
    v.clear();
    println!("{:?}", v);
    println!("{}", Vec::<u8>::with_capacity(12).capacity() >= 12);
}

fn looked_at() {
    println!("looked at");
    let v = vec![3, 8, 13, 21];
    let a = [3u8, 8, 13];
    let s = &v[1..];
    println!("{} {} {}", v.len(), a.len(), s.len());
    println!("{} {} {}", v.is_empty(), a.is_empty(), s[..0].is_empty());
    println!("{:?} {:?} {:?}", v.first(), a.last(), s.first());
    println!("{:?} {:?} {:?}", v.get(3), a.get(3), s.get(1));
    println!("{} {} {}", v.contains(&13), a.contains(&9), s.contains(&3));
    println!("{:?} {:?}", v.binary_search(&13), a.binary_search(&9));
    println!("{:?} {:?}", v.split_at(1), a.split_at(3));
    println!("{:?} {:?}", v.split_first(), s[..0].split_first());
    println!("{:?} {:?}", a.split_last(), s.split_last());
    println!("{:?}", v.chunks(3).collect::<Vec<_>>());
    println!("{:?}", v.chunks_exact(3).collect::<Vec<_>>());
    println!("{:?}", v.rchunks(3).collect::<Vec<_>>());
    println!("{:?}", a.windows(2).map(|w| w[1] - w[0]).collect::<Vec<_>>());
    println!("{:?}", v.iter().rev().collect::<Vec<_>>());
    println!("{:?} {:?}", a.iter().max(), s.iter().sum::<i32>());
    println!("{:?} {:?} {:?}", v.to_vec(), a.to_vec(), s.to_vec());
    println!("{:?} {:?}", a.repeat(2), s.repeat(0));
    println!("{:?}", a.as_slice());
    println!("{:?}", a.map(|n| n as f64 / 2.0));
    println!("{:?}", v.partition_point(|n| *n < 10));
    println!("{} {} {}", v.is_sorted(), a.starts_with(&[3]), s.ends_with(&[21]));
}

fn changed_in_place() {
    println!("changed in place");
    let mut v = vec![5, 3, 9, 1, 7];
    let mut a = [5, 3, 9, 1, 7, 2];
    v.swap(0, 4);
    a.swap(1, 1);
    v.reverse();
    println!("{:?} {:?}", v, a);
    v.sort();
    a[1..5].sort_unstable();
    println!("{:?} {:?}", v, a);
    v.sort_by(|x, y| y.cmp(x));
    a.sort_unstable_by(|x, y| (x % 3).cmp(&(y % 3)).then(x.cmp(y)));
    println!("{:?} {:?}", v, a);
    v.sort_by_key(|n| (n % 2, *n));
    a.sort_unstable_by_key(|n| std::cmp::Reverse(*n));
    println!("{:?} {:?}", v, a);
    a.sort_by_cached_key(|n| n.to_string());
    println!("{:?}", a);
    if let Some(first) = v.first_mut() {
        *first += 100;
    }
    *v.last_mut().unwrap() -= 100;
    *a.get_mut(2).unwrap() = 0;
    println!("{:?} {:?}", v, a);
    println!("{:?}", a.get_mut(6));
    for n in v.iter_mut() {
        *n *= 2;
    }
    for pair in a.chunks_mut(4) {
        pair[0] = 77;
    }
    for pair in v.chunks_exact_mut(2) {
        pair.swap(0, 1);
    }
    println!("{:?} {:?}", v, a);
    {
        let (left, right) = a.split_at_mut(3);
        left[0] = right[1];
        right[2] = left[1];
    }
    println!("{:?}", a);
    v.rotate_left(2);
    a.rotate_right(1);
    println!("{:?} {:?}", v, a);
    v[1..].fill(4);
    a[..2].copy_from_slice(&[8, 9]);
    println!("{:?} {:?}", v, a);
    let mut names = [String::from("ebb"), String::from("flow")];
    names.clone_from_slice(&[String::from("neap"), String::from("spring")]);
    names[0].push('!');
    println!("{:?}", names);
    names.fill(String::from("slack"));
    println!("{:?}", names);
}

fn dropped() {
    println!("dropped");
    let mut v = vec![buoy(3, "a"), buoy(1, "b"), buoy(1, "b"), buoy(2, "c"), buoy(9, "d")];
    println!("dedup");
    v.dedup();
    println!("retain");
    v.retain(|b| b.depth != 2);
    println!("truncate");
    v.truncate(2);
    println!("resize up");
    v.resize(4, buoy(5, "e"));
    println!("resize down");
    v.resize(3, buoy(6, "f"));
    println!("fill");
    v[1..].fill(buoy(7, "g"));
    println!("clone_from_slice");
    let from = [buoy(8, "h")];
    v[..1].clone_from_slice(&from);
    println!("drain");
    drop(v.drain(..1).collect::<Vec<_>>());
    println!("remove");
    drop(v.remove(0));
    println!("pop");
    let last = v.pop();
    println!("{:?} {}", last.as_ref().map(|b| b.depth), v.len());
    println!("extend_from_slice");
    v.extend_from_slice(&from);
    println!("clear");
    v.clear();
    println!("end");
}

fn by_their_own_rules() {
    println!("by their own rules");
    let mut v = vec![Tail(31), Tail(12), Tail(22), Tail(5), Tail(41)];
    v.sort();
    println!("{:?}", v);
    println!("{:?}", v.binary_search(&Tail(102)).is_ok());
    println!("{} {}", v.contains(&Tail(1005)), v.contains(&Tail(3)));
    v.dedup();
    println!("{:?}", v);
    let mut named = vec![buoy(2, "w"), buoy(1, "x")];
    named.sort_by_key(|b| b.depth);
    println!("{}", named[0].name);
}

fn joined() {
    println!("joined");
    let words = vec!["ebb", "and", "flow"];
    println!("{} {}", words.join(" "), words.concat());
    let owned = [String::from("a"), String::from("b")];
    println!("{} {}", owned.join(", "), owned.concat());
    println!("{}", owned[..1].join(", "));
    let rows = vec![vec![1, 2], vec![], vec![3]];
    println!("{:?}", rows.concat());
    println!("{:?}", [[1, 2], [3, 4]].concat());
    println!("{:?}", [&[1u8, 2][..], &[3]].concat());
}

fn of_rows() {
    println!("of rows");
    let mut rows = vec![vec![1, 2], vec![3]];
    rows[1].push(4);
    rows.first_mut().unwrap().push(9);
    rows.last_mut().unwrap().clear();
    if let Some(row) = rows.get_mut(1) {
        row.push(6);
    }
    for row in rows.iter_mut() {
        row.insert(0, 0);
    }
    println!("{:?}", rows);
    rows.swap(0, 1);
    println!("{:?}", rows);
    let mut grid = [[0; 3]; 2];
    grid[1].fill(5);
    grid.reverse();
    println!("{:?} {:?}", grid, grid.map(|row| row.len()));
}

// handed over by its path, and through a reference and a Box
fn by_path() {
    println!("by path");
    let rows = vec![vec![2, 1], vec![], vec![7]];
    println!("{:?}", rows.iter().map(Vec::len).collect::<Vec<_>>());
    println!("{:?}", rows.iter().filter(|r| !Vec::is_empty(r)).count());
    println!("{:?}", rows.iter().map(|r| <[i32]>::first(r)).collect::<Vec<_>>());
    println!("{:?}", rows.iter().map(Vec::as_slice).map(|r| r.len()).sum::<usize>());
    let mut v = Vec::<i32>::new();
    Vec::push(&mut v, 3);
    Vec::extend_from_slice(&mut v, &[1, 2]);
    <[i32]>::sort(&mut v);
    println!("{:?} {:?}", Vec::pop(&mut v), v);
    println!("{:?}", <[i32]>::contains(&v, &2));
    let lent = &mut v;
    lent.push(8);
    lent.reverse();
    println!("{:?} {:?}", lent, lent.last());
    let mut held = Box::new(vec![1]);
    held.push(2);
    println!("{:?} {}", held, held.contains(&2));
}

fn main() {
    grown();
    looked_at();
    changed_in_place();
    dropped();
    by_their_own_rules();
    joined();
    of_rows();
    by_path();
}
