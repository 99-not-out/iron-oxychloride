// What a backslash begins in a string has to be an escape that Rust has, and
// one that spells a character. Every string here is refused, each for what
// is wrong with it, and what is wrong with the others is said all the same.

fn main() {
    let high = "a tilde: \xf1";
    let short = "a bell: \x7";
    let digits = "a form feed: \x0g";
    let far = "past the last of them: \u{110000}";
    let half = "half of a pair: \u{d83d}";
    let letters = "no number: \u{pi}";
    let empty = "nothing: \u{}";
    let long = "seven digits: \u{001f600}";
    let open = "no end: \u{1f600";
    let bare = "no braces: \u00e9";
    let under = "an underscore first: \u{_e9}";
    let unknown = "a path: C:\files\query";
    let twice = "one \xzz, and another \u{12_3x}";
    println!("{}{}{}{}{}{}", high, short, digits, far, half, letters);
    println!("{}{}{}{}{}{}{}", empty, long, open, bare, under, unknown, twice);

    // and in the bytes of one, where a byte may be any, and a character only
    // one of ASCII's
    let byte = b"any byte: \xf1";
    let wide = b"caf\u{e9}";
    let written = b"café";
    let raw = br"caf\é";
    let other = b"a path: C:\query \xg0";
    println!("{:?}{:?}{:?}{:?}{:?}", byte, wide, written, raw, other);

    // where the words to print are, nothing more is said than this
    println!("{} is \u{no}t {}", 1, 2);
}
