// Something generic is gone over once for each set of types it is used with,
// and a method that a trait gives by default once for each type that has it:
// but what is wrong in one of them is wrong once, however many of them show
// it. Every function here is refused once; moved_in_generics.expected says
// where.

use std::fmt::Display;

struct Tray<T> {
    seeds: Vec<T>,
    label: String,
}

trait Sown {
    fn name(&self) -> String;

    fn announce(&self) -> usize {
        let name = self.name();
        let length = shout(name);
        println!("{}", name);
        length
    }
}

struct Bean;

struct Pea;

impl Sown for Bean {
    fn name(&self) -> String {
        String::from("bean")
    }
}

impl Sown for Pea {
    fn name(&self) -> String {
        String::from("pea")
    }
}

fn shout(word: String) -> usize {
    word.len()
}

fn plant<T>(_seed: T) {}

fn both_ways<T: Clone>(one: T) -> (T, T) {
    plant(one);
    (one.clone(), one)
}

fn kept_and_given<T: Display>(seed: T) -> String {
    let given = seed;
    format!("{} {}", given, seed)
}

fn swapped<A, B>(pair: (A, B)) -> (B, A) {
    let (a, b) = pair;
    let again = pair;
    plant(again);
    (b, a)
}

fn run_twice<T, F: FnOnce(T) -> T>(grow: F, seed: T) -> T {
    let sprout = grow(seed);
    grow(sprout)
}

impl<T> Tray<T> {
    fn emptied_twice(self) -> (Vec<T>, Vec<T>) {
        let first = self.seeds;
        (first, self.seeds)
    }

    fn relabelled(self, label: String) -> Tray<T> {
        let tray = Tray { seeds: self.seeds, label };
        shout(label);
        tray
    }

    fn first_two(self) -> (Option<T>, Option<T>) {
        let mut seeds = self.seeds.into_iter();
        let rest = seeds;
        (seeds.next(), rest.last())
    }
}

fn main() {
    both_ways(String::from("oak"));
    both_ways(vec![1, 2]);
    both_ways(3);
    kept_and_given(String::from("ash"));
    kept_and_given(7);
    swapped((String::from("elm"), vec![1]));
    swapped((1, 2.5));
    run_twice(|seed: String| seed, String::from("yew"));
    run_twice(|seed| seed + 1, 1);
    let numbers = Tray { seeds: vec![1, 2, 3], label: String::from("numbers") };
    let words = Tray { seeds: vec![String::from("fir")], label: String::from("words") };
    numbers.emptied_twice();
    words.emptied_twice();
    let numbers = Tray { seeds: vec![1, 2, 3], label: String::from("numbers") };
    let words = Tray { seeds: vec![String::from("fir")], label: String::from("words") };
    numbers.relabelled(String::from("counts"));
    words.relabelled(String::from("names"));
    let numbers = Tray { seeds: vec![1, 2, 3], label: String::from("numbers") };
    let words = Tray { seeds: vec![String::from("fir")], label: String::from("words") };
    numbers.first_two();
    words.first_two();
    println!("{} {}", Bean.announce(), Pea.announce());
}
