// Text taken apart: at what is looked for, with it or without it, from either
// end, a few parts at a time, at a byte; and what else can be asked of it.

fn all<'a>(parts: impl Iterator<Item = &'a str>) -> String {
    parts.map(|p| format!("<{p}>")).collect()
}

fn main() {
    // ---- at what is looked for
    let line = "a, b,, c,";
    println!(
        "{} {}",
        all(line.split_terminator(',')),
        all(line.split(','))
    );
    println!("{}", all(line.rsplit_terminator(',')));
    println!(
        "{} {}",
        all(line.split_inclusive(',')),
        all("x\ny\n".split_inclusive('\n'))
    );
    println!(
        "{} {}",
        all("".split_inclusive('-')),
        all("".split_terminator('-'))
    );
    println!(
        "{} {}",
        all("a--b-c".split_inclusive("--")),
        all("one2two3".split_inclusive(char::is_numeric))
    );
    println!(
        "{} {} {}",
        all(line.rsplitn(2, ',')),
        all(line.rsplitn(1, ',')),
        all(line.rsplitn(0, ','))
    );
    println!("{}", all("k=v=w".rsplitn(9, '=')));
    println!("{}", all("lion::tiger::leopard".rsplitn(2, "::")));
    println!(
        "{}",
        all("  one\ttwo \u{a0}three\u{2003}four ".split_ascii_whitespace())
    );
    println!("{:?}", "a b".split_ascii_whitespace().next_back());
    println!("{:?}", line.split_terminator(',').rev().collect::<Vec<_>>());

    // ---- where it is
    println!(
        "{:?}",
        "abcXéabcYabc".match_indices("abc").collect::<Vec<_>>()
    );
    println!(
        "{:?}",
        "abcXéabcYabc".rmatch_indices("abc").collect::<Vec<_>>()
    );
    println!(
        "{:?}",
        "é1ü22".match_indices(char::is_numeric).collect::<Vec<_>>()
    );
    println!(
        "{:?} {:?}",
        "ababa".rmatch_indices("aba").collect::<Vec<_>>(),
        "ababa".match_indices("aba").count()
    );
    println!(
        "{:?}",
        "1abc2abc3".rmatches(char::is_numeric).collect::<Vec<_>>()
    );
    println!(
        "{} {}",
        "foo foo 123 foo".replacen("foo", "new", 2),
        "a1b2c3".replacen(char::is_numeric, "", 1)
    );
    println!(
        "{} {}",
        "none".replacen('x', "y", 3),
        "aaa".replacen('a', "b", 0)
    );

    // ---- at a byte
    let word = "né!";
    let whole: Vec<bool> = (0..6).map(|at| word.is_char_boundary(at)).collect();
    println!("{whole:?}");
    println!(
        "{} {} {}",
        word.floor_char_boundary(2),
        word.ceil_char_boundary(2),
        word.floor_char_boundary(9)
    );
    println!(
        "{:?} {:?} {:?}",
        word.split_at_checked(1),
        word.split_at_checked(2),
        word.split_at_checked(5)
    );
    let mut two = String::from("héllo");
    let (left, right) = two.split_at_mut(3);
    left.make_ascii_uppercase();
    right.make_ascii_uppercase();
    println!("{two}");

    // ---- a String taken apart
    let mut text = String::from("Hello, wörld");
    let tail = text.split_off(7);
    println!("{text:?} {tail:?}");
    let mut long = String::from("αβγδ rest");
    let taken: String = long.drain(..4).collect();
    println!("{taken} {long}");
    println!(
        "{:?} {long}",
        long.drain(2..=3).rev().collect::<Vec<char>>()
    );
    long.drain(..);
    println!("{:?} {}", long, long.is_empty());
    let mut again = String::from("ab-");
    again.extend_from_within(..2);
    println!("{again}");
    let mut boxed: Box<str> = again.into_boxed_str();
    boxed.make_ascii_uppercase();
    println!("{boxed} {} {}", boxed.len(), boxed.to_string() + "!");
    let mut lower = String::from("mixed Case");
    lower.as_mut_str().make_ascii_uppercase();
    println!("{lower}");
    let lasting: &'static mut str = String::from("leak").leak();
    println!("{lasting}");

    // ---- as it would be written, and as it is in other alphabets
    println!(
        "{} {}",
        "a\n\"é'\u{7f}".escape_debug(),
        "é\n".escape_unicode()
    );
    println!("{} {}", '\''.escape_debug(), 'é'.escape_debug().count());
    println!("{:?}", "a€😀".encode_utf16().collect::<Vec<u16>>());
    println!("{:?}", String::from_utf16(&[97, 8364, 55357, 56832]));
    println!(
        "{:?} {}",
        String::from_utf16(&[97, 55357]).is_err(),
        String::from_utf16_lossy(&[97, 55357, 98])
    );
    println!("{} {}", 'a'.len_utf16(), '😀'.len_utf16());
    let mut room = [0u8; 4];
    println!(
        "{} {:?}",
        'é'.encode_utf8(&mut room).len(),
        'é'.encode_utf8(&mut [0; 2])
    );
    println!("{room:?}");
    let mut units = [0u16; 2];
    println!("{:?}", '😀'.encode_utf16(&mut units));
    let mut letter = 'q';
    letter.make_ascii_uppercase();
    println!("{letter}");

    // ---- its ends
    println!(
        "{:?} {:?} {:?}",
        " a b\n".trim_ascii(),
        " a ".trim_ascii_start(),
        " a ".trim_ascii_end()
    );
    println!(
        "{:?} {:?}",
        "\u{a0}x".trim_ascii(),
        "xxaxx".trim_end_matches('x')
    );

    // ---- a part of it, if it has one there
    println!(
        "{:?} {:?} {:?}",
        word.get(1..3),
        word.get(1..2),
        word.get(2..)
    );
    println!(
        "{:?} {:?} {:?}",
        word.get(..=0),
        word.get(3..9),
        word.get(..)
    );
}
