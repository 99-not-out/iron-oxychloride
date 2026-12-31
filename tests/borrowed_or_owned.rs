// `Cow`: what is lent for as long as that will do, and is owned from when it
// has to be. Asked as what it holds; matched, compared, shown, put in maps;
// and taken where text or a row is wanted.

use std::borrow::{Borrow, Cow};
use std::collections::{HashMap, HashSet};

fn tidy(name: &str) -> Cow<'_, str> {
    if name.contains(' ') {
        Cow::Owned(name.replace(' ', "_"))
    } else {
        Cow::Borrowed(name)
    }
}

fn kind<T: ?Sized + ToOwned>(value: &Cow<'_, T>) -> &'static str {
    match value {
        Cow::Borrowed(_) => "lent",
        Cow::Owned(_) => "owned",
    }
}

fn positive(row: &[i32]) -> Cow<'_, [i32]> {
    let mut out = Cow::Borrowed(row);
    for at in 0..out.len() {
        if out[at] < 0 {
            out.to_mut()[at] = -out[at];
        }
    }
    out
}

fn shout<'a>(text: impl Into<Cow<'a, str>>) -> String {
    let mut text: Cow<'a, str> = text.into();
    text.to_mut().push('!');
    text.into_owned()
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
struct Label<'a> {
    text: Cow<'a, str>,
    size: u8,
}

impl<'a> Label<'a> {
    fn new(text: impl Into<Cow<'a, str>>, size: u8) -> Self {
        Label {
            text: text.into(),
            size,
        }
    }
    fn keep(self) -> Label<'static> {
        Label {
            text: Cow::Owned(self.text.into_owned()),
            size: self.size,
        }
    }
}

#[derive(Debug, Clone, PartialEq)]
struct Settings {
    depth: u32,
    name: String,
}

fn deeper(settings: &mut Cow<'_, Settings>) {
    if settings.depth < 3 {
        settings.to_mut().depth = 3;
    }
}

fn length(text: &str) -> usize {
    text.len()
}

fn main() {
    // ---- which it is
    for name in ["plain", "two words"] {
        let tidied = tidy(name);
        println!("{tidied} {tidied:?} {} {}", kind(&tidied), tidied.len());
    }
    match tidy("a b") {
        Cow::Borrowed(text) => println!("lent {text}"),
        Cow::Owned(text) => println!("owned {text} {}", text.capacity() >= 3),
    }

    // ---- asked as what it holds
    let word = tidy("sea shell");
    println!(
        "{} {} {}",
        word.to_uppercase(),
        word.starts_with("sea"),
        length(&word)
    );
    println!(
        "{:?} {:?}",
        word.split('_').collect::<Vec<_>>(),
        word.chars().rev().next()
    );
    println!("{} {}", &word[4..], word.as_ref().len());
    let lent: &str = word.borrow();
    println!("{lent} {:>12}|{:-<11}|", word, tidy("x"));

    // ---- owned from when it is changed
    let row = [1, 2, 3];
    let other = [1, -2, 3];
    let (same, changed) = (positive(&row), positive(&other));
    println!("{same:?} {} {changed:?} {}", kind(&same), kind(&changed));
    println!("{} {}", same.iter().sum::<i32>(), same == changed);
    println!("{other:?}");
    println!("{} {}", shout("hey"), shout(String::from("you")));
    let own = String::from("mine");
    println!("{} {own}", shout(&own));
    let mut both = Cow::Borrowed("left");
    both += " and ";
    both += "right";
    println!("{both}");
    println!("{}", both + "?");

    // ---- of a type of ours
    let base = Settings {
        depth: 1,
        name: "base".into(),
    };
    let mut mine = Cow::Borrowed(&base);
    println!("{} {} {}", mine.depth, mine.name, kind(&mine));
    deeper(&mut mine);
    println!("{} {} {:?}", mine.depth, kind(&mine), base);
    deeper(&mut mine);
    println!("{:?}", mine.into_owned());

    // ---- compared, in order, and as a key
    let (a, b): (Cow<str>, Cow<str>) = (Cow::Borrowed("ant"), Cow::Owned("ant".to_string()));
    println!(
        "{} {} {} {}",
        a == b,
        a == "ant",
        "bee" == b,
        b == String::from("ant")
    );
    println!(
        "{:?} {} {:?}",
        a.cmp(&b),
        a < Cow::Borrowed("bee"),
        a.clone().max(tidy("z z"))
    );
    let mut counts: HashMap<Cow<str>, u32> = HashMap::new();
    for name in ["x y", "x_y", "z"] {
        *counts.entry(tidy(name)).or_insert(0) += 1;
    }
    println!(
        "{:?} {:?} {}",
        counts.get("x_y"),
        counts.get("z"),
        counts.len()
    );
    let set: HashSet<Cow<'static, str>> = ["a", "b", "a"].into_iter().map(Cow::from).collect();
    println!("{} {}", set.len(), set.contains("b"));
    let mut sorted = vec![tidy("b b"), tidy("a"), tidy("c")];
    sorted.sort();
    println!("{sorted:?} {}", sorted.join("/"));

    // ---- in a struct
    let label = Label::new("near", 2);
    let copy = label.clone();
    println!("{label:?} {} {}", kind(&copy.text), copy == label);
    let kept = copy.keep();
    println!("{} {} {}", kind(&kept.text), kept == label, kept.size);
    println!("{}", Label::new(String::from("far"), 1).text);

    // ---- made from, and into
    let row: Cow<[u8]> = vec![1, 2].into();
    let lent: Cow<[u8]> = (&[3, 4][..]).into();
    println!(
        "{} {} {:?} {:?}",
        kind(&row),
        kind(&lent),
        row.first(),
        lent.to_vec()
    );
    let text: String = tidy("p q").into();
    let gathered: Cow<str> = ["a", "b"].into_iter().collect();
    println!("{text} {gathered} {:?}", Cow::<str>::default());
    let parts: String = vec![tidy("m n"), tidy("o")].into_iter().collect();
    println!("{parts} {}", vec![tidy("m n"), tidy("o")].concat());

    // ---- what the library gives as one
    let read = String::from_utf8_lossy(b"fine");
    let mended = String::from_utf8_lossy(&[104, 255, 105]);
    println!("{read} {} {mended} {}", kind(&read), kind(&mended));
    println!("{}", mended.into_owned() + "!");
    println!(
        "{}",
        std::path::Path::new("a/b")
            .to_string_lossy()
            .replace('/', ".")
    );
}
