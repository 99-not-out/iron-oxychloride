// How far `char_indices` has come, and what it has not come to.
fn word(text: &str) -> (&str, &str) {
    let mut at = text.char_indices();
    while let Some((i, c)) = at.next() {
        if c == ' ' {
            return (&text[..i], at.as_str());
        }
    }
    (text, at.as_str())
}

fn main() {
    println!("{:?} {:?}", word("été à quai"), word("quai"));
    let mut at = "añb€".char_indices();
    println!("{} {:?}", at.offset(), at.as_str());
    println!("{:?} {} {:?}", at.next(), at.offset(), at.as_str());
    println!("{:?} {} {:?}", at.next_back(), at.offset(), at.as_str());
    println!("{:?} {} {:?}", at.nth(1), at.offset(), at.as_str());
    println!("{:?} {} {:?}", at.next(), at.offset(), at.as_str());
    let mut peeked = "xyz".char_indices();
    let kept = peeked.clone();
    peeked.by_ref().take(2).for_each(drop);
    println!("{} {}", peeked.as_str(), kept.as_str());
}
