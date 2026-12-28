// A part of a String that is taken to be changed is the String's own text,
// not a copy of it: `text[..3].make_ascii_uppercase()` changes `text`, and
// so does whatever is done through a `&mut str` cut out of it.

struct Badge {
    owner: String,
    code: String,
}

impl Badge {
    fn initial(&mut self) {
        self.owner[..1].make_ascii_uppercase();
    }

    fn stamp(&mut self, from: usize) {
        let tail = &mut self.code[from..];
        tail.make_ascii_uppercase();
    }
}

trait Hush {
    fn hush(&mut self);
}

impl Hush for str {
    fn hush(&mut self) {
        self.make_ascii_lowercase();
    }
}

fn raise(part: &mut str) -> usize {
    part.make_ascii_uppercase();
    part.len()
}

fn raise_first(text: &mut String) {
    text[..1].make_ascii_uppercase();
}

fn raise_ends(text: &mut str) {
    let last = text.len() - 1;
    text[..1].make_ascii_uppercase();
    text[last..].make_ascii_uppercase();
}

fn main() {
    // each way of writing a range
    let mut line = String::from("quiet little harbour town");
    line[..5].make_ascii_uppercase();
    println!("{}", line);
    line[20..].make_ascii_uppercase();
    println!("{}", line);
    line[6..12].make_ascii_uppercase();
    println!("{}", line);
    line[13..=14].make_ascii_uppercase();
    println!("{}", line);
    line[..=1].make_ascii_lowercase();
    println!("{}", line);
    line[..].make_ascii_lowercase();
    println!("{}", line);
    let middle = 6..12;
    line[middle].make_ascii_uppercase();
    println!("{}", line);
    let (from, to) = (line.find('h').unwrap(), line.len() - 5);
    line[from..to].make_ascii_uppercase();
    println!("{}", line);
    line[3..3].make_ascii_uppercase();
    println!("{} {}", line, line.len());

    // through a `&mut str` that is kept, passed on, or cut again
    let mut word = String::from("lighthouse keeper");
    {
        let light: &mut str = &mut word[..5];
        light.make_ascii_uppercase();
        println!("{} {} {}", light, light.len(), light == "LIGHT");
        let copy = light.to_string();
        light[1..3].make_ascii_lowercase();
        println!("{} {}", light, copy);
    }
    println!("{}", word);
    println!("{} {}", raise(&mut word[11..]), word);
    println!("{} {}", raise(&mut word), word);
    word.make_ascii_lowercase();
    {
        let whole: &mut str = &mut word;
        whole[5..10].make_ascii_uppercase();
        let house = &mut whole[5..10];
        house[..1].make_ascii_lowercase();
    }
    println!("{}", word);
    word[2..][..3].make_ascii_uppercase();
    println!("{}", word);
    (&mut word[11..])[2..4].make_ascii_uppercase();
    println!("{}", word);
    raise_first(&mut word);
    raise_ends(&mut word);
    raise_ends(&mut word[4..8]);
    println!("{}", word);
    word[..7].hush();
    println!("{}", word);
    word.hush();
    println!("{}", word);

    // where the String is a field, or one of several
    let mut badge = Badge { owner: String::from("marit"), code: String::from("kx-204-b") };
    badge.initial();
    badge.stamp(7);
    badge.code[..2].make_ascii_uppercase();
    println!("{} {}", badge.owner, badge.code);
    let mut crew = vec![String::from("anselm"), String::from("brigid"), String::from("cormac")];
    crew[1][..3].make_ascii_uppercase();
    for name in crew.iter_mut() {
        name[..1].make_ascii_uppercase();
    }
    for name in &mut crew {
        let end = name.len();
        name[end - 1..].make_ascii_uppercase();
    }
    println!("{:?}", crew);
    if let Some(last) = crew.last_mut() {
        last[1..3].make_ascii_uppercase();
    }
    println!("{:?}", crew.last());

    // where a character is more than a byte, a range is still in bytes, and
    // only the ASCII letters change
    let mut menu = String::from("crème brûlée à la carte");
    menu[..6].make_ascii_uppercase();
    println!("{}", menu);
    menu[7..].make_ascii_uppercase();
    println!("{} {}", menu, menu.len());
    menu[4..=5].make_ascii_lowercase();
    println!("{}", menu);
    let accent = menu.find('û').unwrap();
    menu[accent..accent + 2].make_ascii_lowercase();
    menu[accent + 2..accent + 3].make_ascii_lowercase();
    println!("{}", menu);

    // a copy is still a copy
    let mut kept = String::from("ferry");
    let mut other = kept[..3].to_string();
    other.make_ascii_uppercase();
    let lent = &kept[3..];
    println!("{} {} {}", kept, other, lent);
    kept[1..].make_ascii_uppercase();
    println!("{} {}", kept, other);

    // and a range that cuts a character in two is refused as it is elsewhere
    menu[..3].make_ascii_lowercase();
    println!("not reached: {}", menu);
}
