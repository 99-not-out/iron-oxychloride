// `.into()` and its kin on a type parameter, where nothing says what is wanted but the bound.
use std::convert::TryInto;
use std::path::Path;

struct Metres(u32);

impl From<Metres> for u64 {
    fn from(m: Metres) -> u64 {
        m.0 as u64 * 100
    }
}

fn total<T: Into<u64>>(items: Vec<T>) -> u64 {
    items.into_iter().map(|x| x.into()).sum()
}

fn product<T: Into<u64>>(items: Vec<T>) -> u64 {
    items.into_iter().map(|x| x.into()).product()
}

fn over<T: Into<u64>>(x: T) -> bool {
    x.into() > 100
}

fn shown<T: Into<u64>>(x: T) -> String {
    format!("{}", x.into())
}

fn longest<T: Into<String>>(items: Vec<T>) -> usize {
    items.into_iter().map(|t| t.into().len()).max().unwrap_or(0)
}

struct Label {
    name: String,
}

impl Label {
    fn rename<S: Into<String>>(&mut self, name: S) -> bool {
        let name = name.into();
        if !name.is_empty() {
            self.name = name;
            return true;
        }
        false
    }
}

fn joined<A, B>(a: A, b: B) -> String
where
    A: Into<String>,
    B: Into<String>,
{
    let mut all = a.into();
    all.push('-');
    all.push_str(&b.into());
    all
}

// the same of what may fail, and of what is lent
fn small<T: TryInto<u8>>(x: T) -> bool {
    x.try_into().is_ok()
}

fn small_or<T: TryInto<u8>>(x: T, or: u8) -> u8 {
    x.try_into().unwrap_or(or) / 2
}

fn length<S: AsRef<str>>(s: S) -> usize {
    s.as_ref().len() + s.as_ref().trim().len()
}

fn rooted<P: AsRef<Path>>(p: P) -> bool {
    p.as_ref().is_absolute()
}

fn main() {
    println!("{} {}", total(vec![Metres(1), Metres(2)]), total(vec![3u8, 4]));
    println!("{} {}", product(vec![Metres(1), Metres(2)]), product(vec![3u32, 4]));
    println!("{} {} {}", over(200u8), over(Metres(1)), shown(7u8));
    println!("{} {}", longest(vec!["oak", "spruce"]), longest(vec![String::from("elm")]));
    let mut label = Label { name: String::from("old") };
    println!("{} {} {}", label.rename(""), label.rename("new"), label.name);
    println!("{} {}", joined("a", String::from("b")), joined('c', "d"));
    println!("{} {} {}", small(7u32), small(700u32), small_or(-1i64, 9));
    println!("{} {} {}", length(" four "), length(String::from("seven")), rooted("/tmp"));
}
