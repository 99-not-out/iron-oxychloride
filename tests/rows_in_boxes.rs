// An array in a Box or an Rc, where a row of any length is wanted of it; and
// what was in a place, when a clone is put there.
use std::rc::Rc;
use std::sync::Arc;

#[derive(Debug, PartialEq)]
struct Plank(u8);

impl Clone for Plank {
    fn clone(&self) -> Plank {
        println!("  copying {}", self.0);
        Plank(self.0 + 100)
    }
}

impl Drop for Plank {
    fn drop(&mut self) {
        println!("  burning {}", self.0);
    }
}

struct Raft {
    lengths: Box<[u16]>,
    names: Rc<[String]>,
}

fn steps(n: u8) -> Box<[u8]> {
    if n == 0 {
        Box::new([])
    } else if n < 3 {
        Box::new([n])
    } else {
        vec![n; 3].into_boxed_slice()
    }
}

fn shared(long: bool) -> Rc<[i32]> {
    match long {
        true => Rc::new([1, 2, 3, 4]),
        false => Rc::new([9]),
    }
}

fn total(row: Box<[u64]>) -> u64 {
    row.iter().sum()
}

fn refill<T: Clone>(place: &mut T, with: &T) {
    place.clone_from(with);
}

fn main() {
    for n in [0, 2, 5] {
        println!("{:?}", steps(n));
    }
    println!("{:?} {:?}", shared(true), shared(false));
    println!("{} {}", total(Box::new([4, 5, 6])), total(Box::new([])));

    let raft = Raft {
        lengths: Box::new([300, 20]),
        names: Rc::new(["fore".to_string(), "aft".to_string()]),
    };
    println!("{:?} {:?}", raft.lengths, raft.names);
    let rows: Vec<Box<[char]>> = vec![Box::new(['a']), Box::new(['b', 'c'])];
    println!("{rows:?}");

    // of a variable, and by a cast
    let fixed = Box::new([7u8; 3]);
    let mut open: Box<[u8]> = fixed;
    open[1] = 8;
    println!("{open:?} {}", open.len());
    let cast = Box::new([1i8, -1]) as Box<[i8]>;
    println!("{cast:?}");
    let all = Arc::new([1, 2, 3]);
    let part: Arc<[i32]> = all.clone();
    println!("{} {:?} {}", all[0], &part[1..], Arc::strong_count(&all));

    // what owns the row, and the text, made to grow again
    let mut grown = open.into_vec();
    grown.push(9);
    println!("{grown:?}");
    let word: Box<str> = "raf".into();
    let mut word = word.into_string();
    word.push('t');
    println!("{word}");

    let planks: Box<[Plank]> = Box::new([Plank(1), Plank(2)]);
    println!("gone");
    drop(planks);

    // a clone in the place of what was there
    println!("fewer");
    let mut stack = vec![Plank(3), Plank(4), Plank(5)];
    let other = vec![Plank(6)];
    stack.clone_from(&other);
    println!("more");
    let several = vec![Plank(7), Plank(8), Plank(9)];
    stack.clone_from(&several);
    println!("{stack:?}");
    println!("one");
    let mut spare = Some(Plank(10));
    refill(&mut spare, &Some(Plank(11)));
    refill(&mut spare, &None);
    let mut boxed = Box::new(Plank(12));
    boxed.clone_from(&Box::new(Plank(13)));
    println!("counted");
    let mut held = Rc::new(Plank(14));
    let kept = Rc::new(Plank(15));
    held.clone_from(&kept);
    println!("{} {held:?}", Rc::strong_count(&kept));
    println!("end");
}
