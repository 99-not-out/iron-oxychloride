// What a `str` and a `String` have of their own, each method at least once:
// called after a dot, by the path of the type, and handed over as a function.

fn counted(name: &str, n: usize) {
    println!("{:<22}{}", name, n);
}

fn asked(name: &str, b: bool) {
    println!("{:<22}{}", name, b);
}

fn shown(name: &str, text: &str) {
    println!("{:<22}[{}]", name, text);
}

fn pieces<'a>(name: &str, parts: impl Iterator<Item = &'a str>) {
    println!("{:<22}{:?}", name, parts.collect::<Vec<_>>());
}

fn read_only() {
    let line = "  Kestrel, merlin,, Hobby\t";
    counted("len", line.len());
    counted("len by path", str::len(line));
    asked("is_empty", line.is_empty());
    asked("is_empty of nothing", "".is_empty());
    asked("is_ascii", line.is_ascii());
    asked("is_ascii", "gyrfalc\u{f6}n".is_ascii());

    shown("trim", line.trim());
    shown("trim_start", line.trim_start());
    shown("trim_end", line.trim_end());
    shown("trim by path", str::trim(line));
    shown("trim_matches", "--=perch=--".trim_matches('-'));
    shown("trim_matches", "xyperchyx".trim_matches(['x', 'y']));
    shown("trim_start_matches", "ababcab".trim_start_matches("ab"));
    shown("trim_end_matches", "ababcab".trim_end_matches("ab"));
    shown("trim_end_matches", "wing42".trim_end_matches(|c: char| c.is_ascii_digit()));

    asked("contains", line.contains("merlin"));
    asked("contains", line.contains('q'));
    asked("starts_with", line.starts_with("  K"));
    asked("starts_with", line.starts_with(char::is_whitespace));
    asked("ends_with", line.ends_with('\t'));
    println!("{:<22}{:?} {:?}", "find", line.find(','), line.find("eagle"));
    println!("{:<22}{:?} {:?}", "rfind", line.rfind(','), line.rfind(char::is_uppercase));

    println!("{:<22}{:?} {:?}", "strip_prefix", "un-ringed".strip_prefix("un-"), "ringed".strip_prefix("un-"));
    println!("{:<22}{:?} {:?}", "strip_suffix", "nests".strip_suffix('s'), "nest".strip_suffix('s'));
    println!("{:<22}{:?} {:?}", "split_once", "tag=17=b".split_once('='), "tag".split_once('='));
    println!("{:<22}{:?} {:?}", "rsplit_once", "tag=17=b".rsplit_once("="), "tag".rsplit_once("="));
    println!("{:<22}{:?}", "split_at", "windhover".split_at(4));

    pieces("split", line.split(','));
    pieces("split", "a1b22c".split(char::is_numeric));
    pieces("split back to front", "a-b-c".split('-').rev());
    pieces("rsplit", "a::b::c".rsplit("::"));
    pieces("splitn", "a b c d".splitn(3, ' '));
    pieces("split_whitespace", line.split_whitespace());
    pieces("lines", "one\ntwo\r\n\nfour".lines());
    pieces("matches", "a1b22c".matches(|c: char| c.is_ascii_digit()));

    println!("{:<22}{:?}", "chars", "h\u{e9}ron".chars().collect::<Vec<char>>());
    println!("{:<22}{:?}", "chars back to front", "h\u{e9}ron".chars().rev().collect::<String>());
    println!("{:<22}{:?}", "char_indices", "h\u{e9}r".char_indices().collect::<Vec<_>>());
    println!("{:<22}{:?}", "bytes", "h\u{e9}r".bytes().collect::<Vec<u8>>());
    println!("{:<22}{:?}", "as_bytes", "h\u{e9}r".as_bytes());
    println!("{:<22}{}", "escape_default", "tab\t \u{e9}".escape_default());

    shown("replace", &line.replace(',', ";"));
    shown("replace", &"to and fro and to".replace("to", &String::from("up")));
    shown("repeat", &"ki-".repeat(3));
    shown("to_uppercase", &"stra\u{df}e".to_uppercase());
    shown("to_lowercase", &"KESTREL \u{c9}".to_lowercase());
    shown("to_ascii_uppercase", &"kestrel \u{e9}".to_ascii_uppercase());
    shown("to_ascii_lowercase", &"KESTREL \u{c9}".to_ascii_lowercase());
    asked("eq_ignore_ascii_case", "Hobby".eq_ignore_ascii_case("hOBBY"));
    println!("{:<22}{:?} {:?}", "parse", "0042".parse::<u16>(), "x".parse::<u16>().is_err());
}

fn grown_and_cut() {
    let mut log = String::new();
    asked("String::is_empty", log.is_empty());
    log.push_str("falcon");
    log.push('s');
    log.push_str(&String::from(" fly"));
    shown("push, push_str", &log);
    println!("{:<22}{:?}", "pop", log.pop());
    println!("{:<22}{:?}", "pop of nothing", String::new().pop());
    log.insert(0, '>');
    log.insert_str(1, "> ");
    shown("insert, insert_str", &log);
    println!("{:<22}{:?}", "remove", log.remove(0));
    log.truncate(7);
    shown("truncate", &log);
    log.retain(|c| c != 'l' && c != ' ');
    shown("retain", &log);
    log.replace_range(1..3, "AL");
    shown("replace_range", &log);
    log.replace_range(..=0, "");
    shown("replace_range", &log);
    log.replace_range(2.., "!");
    shown("replace_range", &log);
    log.make_ascii_lowercase();
    shown("make_ascii_lowercase", &log);
    log.make_ascii_uppercase();
    shown("make_ascii_uppercase", &log);
    shown("as_str", log.as_str());
    counted("String::len", log.len());
    println!("{:<22}{:?}", "String::as_bytes", log.as_bytes());
    println!("{:<22}{:?}", "into_bytes", log.clone().into_bytes());
    log.clear();
    shown("clear", &log);

    let mut roomy = String::with_capacity(40);
    asked("capacity", roomy.capacity() >= 40);
    roomy.reserve(100);
    roomy.reserve_exact(200);
    asked("reserve", roomy.capacity() >= 200);
    roomy.push_str("snug");
    roomy.shrink_to(10);
    roomy.shrink_to_fit();
    asked("shrink_to_fit", roomy.capacity() >= roomy.len());
    shown("and it is still", &roomy);
}

fn from_bytes() {
    println!("{:?}", String::from_utf8(vec![0x6b, 0xc3, 0xa9]));
    println!("{:?}", std::str::from_utf8(&[0x6b, 0x69]));
    println!("{}", String::from_utf8_lossy(&[0x6b, 0xff, 0x69]));
    let broken = String::from_utf8(vec![0x6b, 0xff, 0x69]).unwrap_err();
    println!("{} {:?}", broken.utf8_error().valid_up_to(), broken.utf8_error().error_len());
    println!("{:?} {:?}", broken.as_bytes(), broken.utf8_error());
    println!("{:?}", broken.into_bytes());
    let cut_short = std::str::from_utf8(&[0x6b, 0xc3]).unwrap_err();
    println!("{} {:?} {}", cut_short.valid_up_to(), cut_short.error_len(), cut_short);
}

fn handed_over() {
    let names = vec![String::from(" osprey"), String::from("harrier "), String::from("kite")];
    println!("{:?}", names.iter().map(String::len).collect::<Vec<_>>());
    println!("{:?}", names.iter().map(String::as_str).map(str::trim).collect::<Vec<_>>());
    println!("{:?}", names.iter().map(|s| s.trim()).map(str::len).sum::<usize>());
    println!("{:?}", names.iter().map(|s| s.as_str()).map(str::to_uppercase).collect::<Vec<_>>());
    println!("{:?}", names.into_iter().map(String::into_bytes).map(|b| b.len()).collect::<Vec<_>>());
    println!("{:?}", ["", "a"].iter().map(|s| str::is_empty(s)).collect::<Vec<_>>());
    println!("{:?}", "up down".split(' ').flat_map(str::chars).filter(|c| *c != 'o').collect::<String>());
    let mut calls = String::new();
    String::push_str(&mut calls, "kee");
    String::push(&mut calls, '!');
    println!("{} {:?}", String::as_str(&calls), String::pop(&mut calls.clone()));
    println!("{:?}", Some("a b").map(str::split_whitespace).map(|words| words.count()));
}

fn main() {
    read_only();
    grown_and_cut();
    from_bytes();
    handed_over();
}
