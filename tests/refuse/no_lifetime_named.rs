// A reference that a function hands back was lent by one of the things that
// it was handed. Where the signature leaves the lifetime out, there has to be
// one thing only that it can be, or a `&self`: if not, it must be named. In a
// struct it must always be.

struct Stamp {
    town: &str,
}

struct Route {
    from: &u32,
    to: &u32,
}

enum Mail {
    Letter(&str),
    Parcel(u32),
}

struct Franked<'a> {
    town: &'a str,
}

struct Tray {
    top: Franked,
}

struct Counter<'a> {
    town: &'a str,
    weigh: fn(&str) -> &str,
    check: Box<dyn Fn(&str) -> usize>,
}

fn nearer(one: &str, other: &str) -> &str {
    if one.len() < other.len() {
        one
    } else {
        other
    }
}

fn from_nowhere() -> &String {
    let made = String::new();
    &made
}

fn both(one: &str, other: &str) -> (&str, &str) {
    (one, other)
}

fn perhaps(one: &str, other: &str) -> Option<&str> {
    if one.is_empty() {
        None
    } else {
        Some(other)
    }
}

fn unnamed(one: &str, other: &str) -> &'_ str {
    if one.is_empty() {
        other
    } else {
        one
    }
}

fn franked(town: &str, other: &str) -> Franked {
    Franked { town: if town.is_empty() { other } else { town } }
}

fn the_first_of(all: &Vec<&str>) -> &str {
    all[0]
}

fn named_alike<'a>(one: &'a str, other: &'a str) -> &str {
    if one.is_empty() {
        other
    } else {
        one
    }
}

fn of_a_number(weight: u32) -> &str {
    if weight > 100 {
        "parcel"
    } else {
        "letter"
    }
}

fn for_ever_and_a_day(one: &'static str, other: &str) -> &str {
    if other.is_empty() {
        one
    } else {
        "none"
    }
}

fn through_a_table(one: &str, table: &dyn Fn(&str) -> usize) -> &str {
    if table(one) > 0 {
        one
    } else {
        ""
    }
}

// These say enough.
fn the_only_one(one: &str, weight: u32) -> &str {
    if weight > 0 {
        one
    } else {
        ""
    }
}

fn out_of_one(top: Franked) -> &str {
    top.town
}

fn by_a_rule(one: &str, rule: fn(&str) -> &str) -> &str {
    rule(one)
}

fn checked(one: &str, check: Box<dyn Fn(&str) -> usize>) -> &str {
    if check(one) > 0 {
        one
    } else {
        ""
    }
}

impl<'a> Franked<'a> {
    fn town(&self, others: &[&str]) -> &str {
        if others.is_empty() {
            self.town
        } else {
            ""
        }
    }

    fn like(one: &Self) -> &str {
        one.town
    }

    fn compared(one: &str, other: &str) -> &str {
        if one.is_empty() {
            other
        } else {
            one
        }
    }

    fn spent(self, one: &str, other: &str) -> &str {
        if one.is_empty() {
            other
        } else {
            one
        }
    }

    fn worn_out(self) -> &str {
        self.town
    }

    fn of_two(one: &Self, other: &Self) -> &str {
        if one.town.is_empty() {
            other.town
        } else {
            one.town
        }
    }
}

trait Carrier {
    fn route(from: &str, to: &str) -> &str;
    fn home(&self, from: &str) -> &str;
}

fn main() {
    println!("{}", nearer("a", "bb"));
    println!("{}", the_only_one("a", 1));
}
