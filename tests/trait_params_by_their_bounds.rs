// What a trait asks of its own type parameters, in its heading or in a `where`, is known of
// them in the methods that it provides.
use std::collections::HashMap;
use std::fmt::Display;
use std::hash::Hash;

trait Store<K: Hash + Eq + Clone, V: Display> {
    fn map(&self) -> &HashMap<K, V>;

    fn has(&self, key: &K) -> bool {
        self.map().contains_key(key)
    }

    fn told(&self, key: &K) -> String {
        match self.map().get(key) {
            Some(value) => format!("<{}>", value),
            None => String::from("<>"),
        }
    }

    fn keys_of(&self) -> usize {
        let keys: Vec<K> = self.map().keys().cloned().collect();
        keys.len()
    }
}

struct Shelf(HashMap<u8, char>);
struct Names(HashMap<String, f32>);

impl Store<u8, char> for Shelf {
    fn map(&self) -> &HashMap<u8, char> {
        &self.0
    }
}

impl Store<String, f32> for Names {
    fn map(&self) -> &HashMap<String, f32> {
        &self.0
    }
    fn told(&self, key: &String) -> String {
        format!("{}?", key)
    }
}

// asked in a `where`, and of a parameter that has a default
trait Scale<By = u32>
where
    By: Copy + Into<u64>,
{
    fn by(&self) -> By;
    fn grown(&self, n: u64) -> u64 {
        let by: u64 = self.by().into();
        n * by
    }
}

struct Double;
struct Tenfold;

impl Scale for Double {
    fn by(&self) -> u32 {
        2
    }
}

impl Scale<u8> for Tenfold {
    fn by(&self) -> u8 {
        10
    }
}

// and by something generic that is bounded by the trait and says the same of the parameters
fn seen<S, K, V>(store: &S, key: K) -> String
where
    S: Store<K, V>,
    K: Hash + Eq + Clone,
    V: Display,
{
    format!("{} {} {}", store.has(&key), store.told(&key), store.keys_of())
}

fn main() {
    let mut shelf = HashMap::new();
    shelf.insert(4u8, 'd');
    let shelf = Shelf(shelf);
    println!("{} {} {} {}", shelf.has(&4), shelf.has(&5), shelf.told(&4), shelf.told(&5));
    let mut names = HashMap::new();
    names.insert(String::from("pi"), 3.25f32);
    let names = Names(names);
    println!("{} {} {}", names.has(&String::from("pi")), names.told(&String::from("pi")), names.keys_of());
    println!("{} | {}", seen(&shelf, 4u8), seen(&names, String::from("e")));
    println!("{} {}", Double.grown(21), Tenfold.grown(21));
}
