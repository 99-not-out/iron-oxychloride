// A reference may have a comparison of its own with another type, beside the
// one that its type has: which is called is what stands on either side.

use std::cmp::Ordering;

#[derive(Debug, Clone, PartialEq)]
struct Name(String);

struct Word<'a>(&'a str);

impl PartialEq<Word<'_>> for Name {
    fn eq(&self, other: &Word) -> bool {
        println!("  a name and a word");
        self.0 == other.0
    }
}

impl PartialEq<Word<'_>> for &Name {
    fn eq(&self, other: &Word) -> bool {
        println!("  a name that is lent and a word");
        self.0 == other.0
    }
}

impl PartialEq<&Word<'_>> for Name {
    fn eq(&self, other: &&Word) -> bool {
        println!("  a name and a word that is lent");
        self.0 == other.0
    }
}

impl<'a> PartialOrd<Word<'_>> for &'a Name {
    fn partial_cmp(&self, other: &Word) -> Option<Ordering> {
        self.0.as_str().partial_cmp(other.0)
    }
}

fn same<A: PartialEq<B>, B>(a: A, b: B) -> bool {
    a == b
}

fn main() {
    let (quay, word) = (Name("quay".to_string()), Word("quay"));
    println!("{}", quay == word);
    println!("{}", &quay == word);
    println!("{}", quay == &word);
    println!("{}", &quay == &word);
    println!("{}", &quay != Word("buoy"));
    println!("{} {}", &quay < word, &quay > Word("buoy"));
    println!("{}", same(&quay, Word("hull")));
    println!("{}", same(quay.clone(), Word("hull")));
    println!("{}", quay == quay.clone() && &quay == &quay);

    let names = [Name("hull".to_string()), quay];
    println!("{:?}", names.iter().position(|name| name == word));
}
