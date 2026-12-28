// A character is one character between quotes, written as itself or as an
// escape; a byte is one of ASCII's, or an escape for any. Each of these is
// refused, and each is said.

fn main() {
    let none = '';
    let two = 'ab';
    let number = '10';
    let tab = '	';
    let quote = ''';
    let high = '\xe9';
    let more = '\u{1f600}!';
    let lone = '\u{dc00}';
    let unknown = '\d';
    let open = '\u{41';
    println!("{}{}{}{}{}{}{}{}{}{}", none, two, number, tab, quote, high, more, lone, unknown, open);

    let byte_wide = b'é';
    let byte_point = b'\u{41}';
    let byte_unknown = b'\q';
    let byte_two = b'ab';
    let byte_none = b'';
    let byte_tab = b'	';
    let byte_short = b'\x4';
    println!("{}{}{}{}", byte_wide, byte_point, byte_unknown, byte_two);
    println!("{}{}{}", byte_none, byte_tab, byte_short);
}

// (a lifetime is a name)
fn first<'1st>(words: &'1st [u8]) -> u8 {
    words[0]
}
