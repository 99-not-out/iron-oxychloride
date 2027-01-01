// A type parameter that an `impl` leaves out is the one that it is by
// default: of a trait too, and above the definition of the type.

use std::collections::hash_map::RandomState;
use std::hash::{BuildHasher, Hash};

trait Kind {
    fn kind(&self) -> String;
}

impl<T> Kind for Shelf<T> {
    fn kind(&self) -> String {
        format!("{} on an open shelf", self.things.len())
    }
}

impl<T> Kind for Shelf<T, Locked> {
    fn kind(&self) -> String {
        format!("{} behind {}", self.things.len(), self.door.0)
    }
}

#[derive(Debug)]
struct Shelf<T, D = Open> {
    things: Vec<T>,
    door: D,
}

#[derive(Debug)]
struct Open;

#[derive(Debug)]
struct Locked(&'static str);

impl<T, const N: usize> From<[T; N]> for Shelf<T> {
    fn from(things: [T; N]) -> Self {
        Shelf {
            things: things.into_iter().collect(),
            door: Open,
        }
    }
}

// (the default is one of the library's)
struct Places<K, S = RandomState> {
    keys: Vec<K>,
    hasher: S,
}

impl<K> FromIterator<K> for Places<K> {
    fn from_iter<I: IntoIterator<Item = K>>(keys: I) -> Self {
        Places {
            keys: keys.into_iter().collect(),
            hasher: RandomState::new(),
        }
    }
}

impl<K: Hash, S: BuildHasher> Places<K, S> {
    fn alike(&self, a: usize, b: usize) -> bool {
        self.hasher.hash_one(&self.keys[a]) == self.hasher.hash_one(&self.keys[b])
    }
}

fn main() {
    let shelf = Shelf::from(["rope", "tar"]);
    println!("{shelf:?}: {}", shelf.kind());
    let locked = Shelf {
        things: vec![1, 2, 3],
        door: Locked("a bolt"),
    };
    println!("{locked:?}: {}", locked.kind());
    let made: Shelf<_> = [0.5].into();
    println!("{}", made.kind());
    let places: Places<String> = ["a", "b", "a"].iter().map(|key| key.to_string()).collect();
    println!("{} {}", places.alike(0, 2), places.alike(0, 1));
}
