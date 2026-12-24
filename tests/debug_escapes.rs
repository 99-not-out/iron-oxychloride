// {:?} shows a char that would not be seen on the page by its number: controls, the
// spaces that are not the plain one, marks that join the letter before them, and the
// code points that are nobody's or anybody's.

fn main() {
    // ones that are seen are printed as they are
    println!("{:?} {:?} {:?} {:?} {:?}", 'é', 'ß', '→', '字', '😀');
    println!("{:?}", "naïve café → 東京 😀");

    // the escapes with names of their own
    println!("{:?} {:?} {:?} {:?} {:?}", '\n', '\t', '\r', '\0', '\\');
    println!("{:?} {:?} {:?} {:?}", '\'', '"', "it's", "say \"when\"");

    // controls, up to and past the end of ASCII
    println!("{:?} {:?} {:?} {:?}", '\u{1}', '\u{1b}', '\u{7f}', '\u{85}');
    println!("{:?}", "bell\u{7}, escape\u{1b}[0m, delete\u{7f}");

    // spaces: the plain one is itself, the others are not
    println!("{:?} {:?} {:?} {:?} {:?}", ' ', '\u{a0}', '\u{2003}', '\u{3000}', '\u{2028}');
    println!("{:?}", "non\u{a0}breaking and zero\u{200b}width");

    // marks that do not stand alone, and the ones that say how text runs
    println!("{:?} {:?} {:?} {:?}", '\u{301}', '\u{20dd}', '\u{ad}', '\u{feff}');
    println!("{:?} {:?}", "cafe\u{301}", "left\u{200f}to\u{200e}right");

    // fillers that take up room and show nothing; and two marks that are shown,
    // though they join the letter before them
    println!("{:?} {:?} {:?} {:?}", '\u{115f}', '\u{1160}', '\u{3164}', '\u{ffa0}');
    println!("{:?} {:?} {:?}", '\u{ff9e}', '\u{ff9f}', "ｶ\u{ff9e} and \u{9be}");

    // private use, and the last code point of all
    println!("{:?} {:?} {:?} {:?}", '\u{e000}', '\u{f8ff}', '\u{10fffd}', char::MAX);

    // inside other things, and laid out
    let odd = vec![Some('\u{a0}'), None, Some('a')];
    println!("{:?} {:?}", odd, ("soft\u{ad}hyphen", '\u{2029}'));
    println!("{:#?}", ["tab\there", "nb\u{a0}sp"]);
    let owned = String::from("zero\u{200b}width");
    println!("{:?} {}", owned, owned.chars().count());

    // {} never escapes: the text is the same length as it was
    let shown = format!("{}", '\u{a0}');
    println!("{} {}", shown.len(), shown.chars().count());
}
