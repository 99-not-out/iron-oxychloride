// What an iterator gives holds what the type of its items says, and no more:
// what the iterator needed for itself is free again when the iterator is
// done with.

struct Text(String);

impl Text {
    fn lengths(&self) -> impl Iterator<Item = usize> + '_ {
        self.0.split(' ').map(|w| w.len())
    }
    fn numbered<'a>(&'a self) -> Box<dyn Iterator<Item = (usize, &'a str)> + 'a> {
        Box::new(self.0.lines().enumerate())
    }
    fn wipe(&mut self) {
        self.0.clear();
    }
}

fn lengths<'a>(line: &'a str) -> Box<dyn Iterator<Item = usize> + 'a> {
    Box::new(line.split(' ').map(|w| w.len()))
}

fn cut<'b, 'a: 'b>(line: &'a str, by: &'b str) -> Box<dyn Iterator<Item = &'a str> + 'b> {
    Box::new(line.split(by))
}

fn main() {
    // numbers, which hold nothing
    let mut text = Text(String::from("ebb flow slack"));
    let found: Vec<usize> = text.lengths().collect();
    text.wipe();
    println!("{:?} {:?}", found, text.0);

    let mut line = String::from("ebb flow");
    let first = lengths(&line).next();
    line.push_str(" slack");
    println!("{:?} {}", first, line);

    // a number out of a pair that has a reference in it
    let mut text = Text(String::from("ebb\nflow"));
    let last = text.numbered().last().map(|(n, _)| n);
    text.wipe();
    println!("{:?}", last);

    // what it is cut at is needed while it is cut
    let line = String::from("ebb, flow, slack");
    let found: Vec<&str> = {
        let by = String::from(", ");
        cut(&line, &by).collect()
    };
    println!("{:?}", found);
    let found: Vec<&str> = {
        let by = String::from(", ");
        line.split(&by).collect()
    };
    println!("{:?}", found);
    let first = {
        let marks = [',', ' '];
        let first = line.split(&marks[..]).next();
        first
    };
    println!("{:?}", first);
    let found: Vec<&str> = {
        let marks = vec!['b', 'k'];
        line.matches(|c| marks.contains(&c)).collect()
    };
    println!("{:?}", found);

    // chars and bytes are their own
    let mut line = String::from("ebb");
    let chars: Vec<char> = line.chars().rev().collect();
    let places: Vec<(usize, char)> = line.char_indices().collect();
    let last = line.bytes().last();
    line.extend(chars);
    println!("{} {:?} {:?}", line, places, last);

    // and an iterator that is not used again is in no one's way
    let mut words = line.split('b');
    println!("{:?}", words.next());
    line.clear();
    println!("{:?}", line);
}
