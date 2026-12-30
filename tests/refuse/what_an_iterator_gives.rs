// An iterator that a function hands back says in its type what the things are
// that it gives, `Item = &'a str`: and those are still lent when the iterator
// itself is long gone.

struct Text(String);

impl Text {
    fn words(&self) -> impl Iterator<Item = &str> {
        self.0.split(' ')
    }
    fn numbered<'a>(&'a self) -> Box<dyn Iterator<Item = (usize, &'a str)> + 'a> {
        Box::new(self.0.lines().enumerate())
    }
    fn wipe(&mut self) {
        self.0.clear();
    }
}

fn words<'a>(line: &'a str) -> impl Iterator<Item = &'a str> {
    line.split(' ')
}

fn cut<'b, 'a: 'b>(line: &'a str, by: &'b str) -> Box<dyn Iterator<Item = &'a str> + 'b> {
    Box::new(line.split(by))
}

fn collected() {
    let mut line = String::from("ebb flow");
    let found: Vec<&str> = words(&line).collect();
    line.clear();
    println!("{:?}", found);
}

fn the_first_of_them() {
    let mut line = String::from("ebb flow");
    let first = words(&line).next();
    line.clear();
    println!("{:?}", first);
}

fn sieved_and_numbered() {
    let mut line = String::from("ebb flow");
    let found: Vec<(usize, &str)> = words(&line).filter(|w| w.len() > 3).enumerate().collect();
    line.clear();
    println!("{:?}", found);
}

fn one_at_a_time() {
    let mut line = String::from("ebb flow");
    let mut found = Vec::new();
    for word in words(&line) {
        found.push(word);
    }
    line.clear();
    println!("{:?}", found);
}

fn of_a_method() {
    let mut text = Text(String::from("ebb flow"));
    let found: Vec<&str> = text.words().collect();
    text.wipe();
    println!("{:?}", found);
}

fn out_of_a_box() {
    let mut text = Text(String::from("ebb\nflow"));
    let found: Vec<(usize, &str)> = text.numbered().collect();
    text.wipe();
    println!("{:?}", found);
}

fn out_of_a_box_in_a_variable() {
    let mut text = Text(String::from("ebb\nflow"));
    let mut lines = text.numbered();
    let first = lines.next();
    text.wipe();
    println!("{:?}", first);
}

fn all_of_a_box_in_a_variable() {
    let by = String::from(" ");
    let found: Vec<&str> = {
        let line = String::from("ebb flow");
        let pieces = cut(&line, &by);
        pieces.collect()
    };
    println!("{:?}", found);
}

fn main() {}
