// An arm of a `match` may ask for a pattern after its `if`, and the arm is
// taken where that matches as well. What it binds is there in the arm, and in
// what the condition asks after it.

use std::cell::{Cell, RefCell};
use std::collections::HashMap;

fn sized(text: Option<&str>) -> String {
    match text {
        Some(text) if let Ok(number) = text.parse::<i32>() => format!("number {number}"),
        Some(text) if let Some((name, value)) = text.split_once('=') => {
            format!("{name} is {value}")
        }
        Some("") => "nothing".to_string(),
        Some(text) => format!("{} letters", text.len()),
        None => "none".to_string(),
    }
}

enum Order {
    Take(String, u32),
    Give(String),
    Count,
}

struct Store {
    shelves: HashMap<String, u32>,
    asked: Cell<u32>,
}

impl Store {
    fn on_hand(&self, name: &str) -> Option<u32> {
        self.asked.set(self.asked.get() + 1);
        self.shelves.get(name).copied()
    }

    fn done(&mut self, order: Order) -> String {
        match order {
            Order::Take(name, count)
                if count > 0
                    && let Some(held) = self.on_hand(&name)
                    && held >= count
                    && let Some(left) = held.checked_sub(count) =>
            {
                self.shelves.insert(name, left);
                format!("{left} left of {held}")
            }
            // what the condition did not take is still there for the next arm
            Order::Take(name, _) | Order::Give(name) if let Some(held) = self.on_hand(&name) => {
                format!("{held} of {name}")
            }
            Order::Take(name, count) => format!("no {count} of {name}"),
            Order::Give(name) => {
                let said = format!("new: {name}");
                self.shelves.insert(name, 1);
                said
            }
            Order::Count => format!("{}", self.shelves.values().sum::<u32>()),
        }
    }
}

struct Loud(&'static str);

impl Drop for Loud {
    fn drop(&mut self) {
        println!("  drop {}", self.0);
    }
}

fn made(name: &'static str, give: bool) -> Option<Loud> {
    println!("  make {name}");
    give.then(|| Loud(name))
}

/// What is dropped, and when: what an arm was given where its condition does
/// not hold is not dropped for it.
fn dropped(first: Option<Loud>, give: bool) -> usize {
    match first {
        Some(held) if let Some(second) = made("second", give) => {
            println!("  both {} {}", held.0, second.0);
            1
        }
        Some(held) if held.0.len() > 9 => 2,
        Some(held) => {
            println!("  only {}", held.0);
            3
        }
        None => 4,
    }
}

/// The same name for what the scrutinee, the pattern and the condition have.
fn the_same_name(x: &Option<Option<String>>) -> String {
    match x {
        Some(x) if let Some(x) = x.as_ref().and_then(|x| x.strip_prefix("a")) => format!("a-{x}"),
        Some(x) if let Some(x) = x => x.clone() + "!",
        Some(x) => format!("{x:?}"),
        x => format!("{x:?}"),
    }
}

fn taken_over(name: Option<String>, x: Option<u8>) -> String {
    match name {
        Some(name)
            if let Some(x) = x
                && let Some(x) = x.checked_sub(3) =>
        {
            name + &x.to_string()
        }
        Some(x) if let Some(name) = x.chars().next() => format!("{name} {x}"),
        x => format!("{x:?}"),
    }
}

fn through_a_loop(words: &[&str]) -> Vec<usize> {
    let mut found = Vec::new();
    let seen = RefCell::new(Vec::<String>::new());
    for word in words {
        match *word {
            "stop" => break,
            w if let Some(at) = seen.borrow().iter().position(|s| s == w) => {
                found.push(at);
                continue;
            }
            w => seen.borrow_mut().push(w.to_string()),
        }
        found.push(100);
    }
    found
}

fn ranges(n: u8, bounds: (u8, u8)) -> &'static str {
    match n {
        0 => "zero",
        n if let (low, high) = bounds
            && (low..high).contains(&n) =>
        {
            "within"
        }
        n if let 200..=255 = n => "large",
        _ => "without",
    }
}

fn changed(row: &mut Vec<u32>) {
    for at in 0..4 {
        match row.get(at).copied() {
            Some(n) if let 0..5 = n => row[at] += 10,
            Some(_) => row[at] = 0,
            None if let Some(last) = row.last_mut() => {
                *last += 1;
                let next = *last * 2;
                row.push(next);
            }
            None => row.push(1),
        }
    }
}

fn main() {
    for text in [Some("12"), Some("a=b"), Some(""), Some("word"), None] {
        println!("{}", sized(text));
    }

    let mut store = Store {
        shelves: HashMap::from([("nail".to_string(), 5)]),
        asked: Cell::new(0),
    };
    let orders = [
        Order::Take("nail".into(), 2),
        Order::Take("nail".into(), 9),
        Order::Take("nail".into(), 0),
        Order::Take("bolt".into(), 1),
        Order::Give("bolt".into()),
        Order::Give("bolt".into()),
        Order::Count,
    ];
    for order in orders {
        println!("{} ({})", store.done(order), store.asked.get());
    }

    for (first, give) in [(Some("first"), true), (Some("first"), false), (None, true)] {
        println!("{}", dropped(first.map(Loud), give));
    }

    for x in [
        Some(Some("abc".into())),
        Some(Some("xyz".into())),
        Some(None),
        None,
    ] {
        println!("{}", the_same_name(&x));
    }
    println!("{}", taken_over(Some("seven ".into()), Some(10)));
    println!("{}", taken_over(Some("two".into()), Some(2)));
    println!("{}", taken_over(Some(String::new()), None));
    println!(
        "{:?}",
        through_a_loop(&["a", "b", "a", "b", "c", "stop", "a"])
    );
    for n in [0, 5, 20, 250] {
        print!("{} ", ranges(n, (3, 9)));
    }
    println!();
    let mut row = vec![3, 8];
    changed(&mut row);
    println!("{row:?}");
}
