// A parameter that is declared `impl Into<String>` is made the String by `.into()`, and
// that is known where it stands: whatever the body does with it next needs nothing else
// to say so.
struct Card {
    name: String,
    tags: Vec<String>,
}

impl Card {
    fn new(name: impl Into<String>) -> Card {
        let name = name.into();
        let loud = name.to_uppercase();
        Card { name, tags: vec![loud] }
    }

    fn tag(mut self, tag: impl Into<String>) -> Card {
        let tag = tag.into();
        if !tag.is_empty() {
            self.tags.push(tag);
        }
        self
    }
}

fn shout(s: impl Into<String>) -> String {
    let s = s.into();
    s.to_uppercase()
}

fn width(n: impl Into<u64>) -> usize {
    let n = n.into();
    n.to_string().len()
}

fn twice(n: impl Into<f64>) -> f64 {
    let x = n.into();
    x * 2.0
}

fn length(s: impl Into<String>) -> usize {
    s.into().len()
}

fn in_a_closure(s: impl Into<String>) -> Vec<String> {
    let make = move || {
        let t = s.into();
        t.repeat(2)
    };
    vec![make()]
}

fn main() {
    let card = Card::new("ace").tag("red").tag(String::from("high")).tag("");
    println!("{} {:?}", card.name, card.tags);
    println!("{} {}", shout("abc"), shout(String::from("x")));
    println!("{} {} {}", width(7u8), width(70000u32), width(123456789012u64));
    println!("{} {}", twice(1.5f32), twice(4u8));
    println!("{} {}", length("four"), length('c'));
    println!("{:?}", in_a_closure("ab"));
}
