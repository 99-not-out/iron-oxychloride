// Every method that a char has here, and those of them that a byte has,
// called as a method, by its path, and handed over as a value: each takes
// the char itself or a reference to it, as Rust's does.

fn kinds() {
    for sample in ['a', 'Z', '7', ' ', '\n', 'é', 'ß', '中', '\u{7f}', '-', '٣'] {
        println!(
            "{:?}: {} {} {} {} {} {} {}",
            sample,
            sample.is_alphabetic(),
            sample.is_alphanumeric(),
            sample.is_numeric(),
            sample.is_uppercase(),
            sample.is_lowercase(),
            sample.is_whitespace(),
            sample.is_control()
        );
    }
}

fn ascii_kinds() {
    for sample in ['a', 'F', 'g', '7', ' ', '\t', 'é', '\u{7f}', '-', '\u{c}'] {
        println!(
            "{:?}: {} {} {} {} {} {} {} {} {} {} {}",
            sample,
            sample.is_ascii(),
            sample.is_ascii_alphabetic(),
            sample.is_ascii_digit(),
            sample.is_ascii_alphanumeric(),
            sample.is_ascii_uppercase(),
            sample.is_ascii_lowercase(),
            sample.is_ascii_whitespace(),
            sample.is_ascii_punctuation(),
            sample.is_ascii_control(),
            sample.is_ascii_hexdigit(),
            sample.is_ascii_graphic()
        );
    }
}

fn digits() {
    println!("{} {} {}", '7'.is_digit(10), 'f'.is_digit(10), 'f'.is_digit(16));
    println!("{:?} {:?} {:?}", '7'.to_digit(10), 'f'.to_digit(16), 'g'.to_digit(16));
    println!("{:?} {:?}", char::to_digit('z', 36), char::is_digit('1', 2));
    let values: Vec<u32> = "40c".chars().filter_map(|c| c.to_digit(16)).collect();
    println!("{:?}", values);
}

fn cases() {
    println!("{} {}", 'q'.to_ascii_uppercase(), 'Q'.to_ascii_lowercase());
    println!("{} {}", 'é'.to_ascii_uppercase(), '3'.to_ascii_lowercase());
    println!("{} {}", 'a'.eq_ignore_ascii_case(&'A'), 'a'.eq_ignore_ascii_case(&'b'));
    println!("{} {} {}", 'ß'.to_uppercase(), 'É'.to_lowercase(), 'ǆ'.to_uppercase());
    let wide: String = 'ß'.to_uppercase().collect();
    println!("{} {:?}", wide, 'A'.to_lowercase().next());
    let loud = 'é'.to_uppercase().to_string();
    println!("{} {}", loud, loud.len());
    let shout: String = "straße".chars().flat_map(char::to_uppercase).collect();
    println!("{}", shout);
}

fn written() {
    println!("{} {} {}", '\t'.escape_default(), '\''.escape_default(), 'é'.escape_default());
    println!("{} {}", 'q'.escape_unicode(), '\u{1f600}'.escape_unicode());
    let spelt: Vec<char> = '\n'.escape_default().collect();
    println!("{:?} {}", spelt, 'x'.escape_default().count());
    println!("{} {} {} {}", 'a'.len_utf8(), 'é'.len_utf8(), '中'.len_utf8(), '\u{1f600}'.len_utf8());
    println!("{}", char::len_utf8('ß'));
}

fn handed_over() {
    let text = "Tide 7 at 04:30, ebb é";
    let digits: String = text.chars().filter(char::is_ascii_digit).collect();
    let letters = text.chars().filter(|c| c.is_alphabetic()).count();
    let spaces = text.chars().filter(|c| char::is_whitespace(*c)).count();
    println!("{} {} {}", digits, letters, spaces);
    println!("{} {}", "abc".chars().all(char::is_alphabetic), "ab1".chars().all(char::is_alphabetic));
    println!("{} {}", "x9".chars().any(char::is_numeric), "x9".chars().all(|c| c.is_ascii()));
    let upper: Vec<char> = "ab".chars().map(|c| c.to_ascii_uppercase()).collect();
    println!("{:?}", upper);
    let first_punct = text.chars().position(|c| c.is_ascii_punctuation());
    println!("{:?}", first_punct);
    let behind = &'k';
    println!("{} {} {}", behind.is_alphabetic(), behind.is_ascii_lowercase(), behind.to_ascii_uppercase());
    let mut slot = 'm';
    let through = &mut slot;
    println!("{} {}", through.is_ascii_alphabetic(), through.to_ascii_uppercase());
    *through = '4';
    println!("{} {:?}", slot.is_ascii_digit(), slot.to_digit(10));
}

fn of_bytes() {
    for byte in [b'a', b'Q', b'5', b' ', b'~', 0x7f, 0xe9] {
        println!(
            "{}: {} {} {} {} {} {} {} {} {} {} {} {} {}",
            byte,
            byte.is_ascii(),
            byte.is_ascii_alphabetic(),
            byte.is_ascii_digit(),
            byte.is_ascii_alphanumeric(),
            byte.is_ascii_uppercase(),
            byte.is_ascii_lowercase(),
            byte.is_ascii_whitespace(),
            byte.is_ascii_punctuation(),
            byte.is_ascii_control(),
            byte.is_ascii_hexdigit(),
            byte.is_ascii_graphic(),
            byte.to_ascii_uppercase(),
            byte.to_ascii_lowercase()
        );
    }
    let numerals: Vec<u8> = b"k4t29".iter().copied().filter(u8::is_ascii_digit).collect();
    println!("{:?}", numerals);
    let loud: Vec<u8> = b"reef".iter().map(u8::to_ascii_uppercase).collect();
    println!("{:?} {}", loud, u8::is_ascii_uppercase(&b'R'));
}

fn main() {
    kinds();
    ascii_kinds();
    digits();
    cases();
    written();
    handed_over();
    of_bytes();
}
