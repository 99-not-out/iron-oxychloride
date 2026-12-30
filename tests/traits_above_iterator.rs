// A trait that asks for `Iterator`, or for one of a given `Item`, of whatever
// implements it: what the library's trait has comes with it.

struct Bells {
    left: u32,
}

impl Iterator for Bells {
    type Item = u32;

    fn next(&mut self) -> Option<u32> {
        if self.left == 0 {
            return None;
        }
        self.left -= 1;
        Some(self.left)
    }
}

// one that nothing implements is read all the same
#[allow(dead_code)]
trait Unrung: Iterator {
    fn hush(&mut self) -> u8;
}

trait Watch: Iterator {
    fn every_other(&mut self) -> Vec<Self::Item> {
        let mut kept = Vec::new();
        while let Some(bell) = self.next() {
            kept.push(bell);
            self.next();
        }
        kept
    }
}

impl Watch for Bells {}

struct Letters<'a> {
    rest: std::str::Chars<'a>,
}

impl Iterator for Letters<'_> {
    type Item = char;

    fn next(&mut self) -> Option<char> {
        self.rest.next()
    }
}

trait Signals: Iterator<Item = char> {
    fn word(&mut self) -> String {
        let mut word = String::new();
        while let Some(letter) = self.next() {
            if letter == ' ' {
                break;
            }
            word.push(letter.to_ascii_uppercase());
        }
        word
    }
}

impl Signals for Letters<'_> {}

fn first_word<S: Signals>(mut signals: S) -> String {
    signals.word()
}

fn total<W>(watch: W) -> u32
where
    W: Watch + Iterator<Item = u32>,
{
    watch.sum()
}

fn main() {
    println!("{:?}", Bells { left: 8 }.every_other());
    println!("{}", total(Bells { left: 5 }));
    let mut letters = Letters {
        rest: "heave to at once".chars(),
    };
    println!("{} {}", letters.word(), letters.word());
    println!("{}", first_word(letters));
    let cloned: Vec<u32> = [3, 4].iter().cloned().collect();
    println!("{cloned:?}");
}
