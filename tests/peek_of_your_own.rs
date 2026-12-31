// An iterator of the program's with a `peek` and a `next_if` of its own: they
// are not those of `Peekable`, which it is not.
struct Words<'a> {
    left: &'a mut std::vec::IntoIter<String>,
}

impl Words<'_> {
    fn peek(&self) -> Option<&str> {
        Some(self.left.as_slice().first()?.as_str())
    }

    fn next_if(&mut self, wanted: impl FnOnce(&str) -> bool) -> Option<String> {
        match self.peek() {
            Some(word) if wanted(word) => self.next(),
            _ => None,
        }
    }

    fn skip_to(&mut self, word: &str) -> usize {
        let mut skipped = 0;
        while self.next_if(|next| next != word).is_some() {
            skipped += 1;
        }
        skipped
    }
}

impl Iterator for Words<'_> {
    type Item = String;

    fn next(&mut self) -> Option<String> {
        self.left.next()
    }
}

fn main() {
    let mut all = ["to", "the", "lee", "of", "Mull"]
        .map(String::from)
        .to_vec()
        .into_iter();
    let mut words = Words { left: &mut all };
    println!("{:?}", words.peek());
    println!(
        "{:?} {:?}",
        words.next_if(|word| word == "from"),
        words.next_if(|word| word == "to")
    );
    println!("{} {:?}", words.skip_to("of"), words.peek());
    let mut peekable = words.peekable();
    println!("{:?}", peekable.peek());
    println!("{:?} {:?}", peekable.next_if_eq("of"), peekable.next());
    println!("{:?}", all.as_slice());
}
