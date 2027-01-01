// What a method takes may be a function of `Self`, and of what `Self` is for an
// impl or a trait; so may be what it gives.

use std::collections::BTreeMap;
use std::fmt::Debug;

#[derive(Debug, Default, Clone, PartialEq)]
struct Log {
    lines: Vec<String>,
    depth: usize,
}

impl Log {
    fn within<F>(&mut self, name: &str, each: F) -> Result<usize, String>
    where
        F: FnOnce(&mut Self) -> Result<usize, String>,
    {
        self.lines.push(format!("{}{name}", " ".repeat(self.depth)));
        self.depth += 1;
        let done = each(self);
        self.depth -= 1;
        done
    }

    fn seen<T, F: Fn(&Self) -> T>(&self, how: F) -> (T, T) {
        (how(self), how(self))
    }

    fn with(mut self, change: impl FnOnce(&mut Self)) -> Self {
        change(&mut self);
        self
    }

    fn all_of(rows: &[&str], make: fn(&str) -> Self) -> Vec<Self> {
        rows.iter().map(|row| make(row)).collect()
    }
}

#[derive(Debug)]
struct Kept<K, V> {
    map: BTreeMap<K, V>,
}

impl<K: Ord + Clone + Debug, V: Default> Kept<K, V> {
    fn entry<R>(&mut self, key: &K, with: impl FnOnce(&mut V, &K) -> R) -> R {
        with(self.map.entry(key.clone()).or_default(), key)
    }

    fn folded<A, F>(&self, from: A, each: F) -> A
    where
        F: Fn(A, &Self, &K) -> A,
    {
        self.map.keys().fold(from, |sum, key| each(sum, self, key))
    }
}

trait Shape: Sized {
    const SIDES: u32;
    fn area(&self) -> u32;
    fn twice<F>(self, grow: F) -> Self
    where
        F: Fn(Self) -> Self,
    {
        grow(grow(self))
    }
    fn told<F: Fn(&Self) -> String>(&self, how: F) -> String;
}

#[derive(Debug)]
struct Square(u32);

impl Shape for Square {
    const SIDES: u32 = 4;
    fn area(&self) -> u32 {
        self.0 * self.0
    }
    fn told<F>(&self, how: F) -> String
    where
        F: Fn(&Self) -> String,
    {
        format!("<{}>", how(self))
    }
}

fn main() {
    let mut log = Log::default();
    let done = log.within("outer", |log| {
        log.within("inner", |log| Ok(log.depth))?;
        log.within("second", |log| Err(format!("at {}", log.depth)))
    });
    println!("{done:?} {log:?}");
    println!("{:?}", log.seen(|log| log.lines.len()));
    println!("{:?}", Log::default().with(|log| log.depth = 7));
    let made = Log::all_of(&["a", "b"], |row| Log {
        lines: vec![row.to_string()],
        depth: 0,
    });
    println!("{made:?}");

    let mut kept = Kept {
        map: BTreeMap::from([(2, 5u8)]),
    };
    println!(
        "{}",
        kept.entry(&2, |v, k| std::mem::replace(v, 9) as i32 + k)
    );
    kept.entry(&1, |v, _| *v += 1);
    println!(
        "{} {kept:?}",
        kept.folded(0, |sum, kept, key| sum * 10 + kept.map[key] as i32)
    );

    println!(
        "{:?} {}",
        Square(2).twice(|s| Square(s.0 * 3)),
        Square::SIDES
    );
    println!("{}", Square(5).told(|s| s.area().to_string()));
}
