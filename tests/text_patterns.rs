// What a method of `str` looks for is a `Pattern`: a char, text by one
// reference or by two, a set of chars, or a test of a char. Each kind, with
// each method that takes one.

fn all<'a>(what: &str, text: &'a str, found: Vec<Option<usize>>, cut: Vec<&'a str>) {
    println!("{:<9}{:?} {:?} {:?}", what, text, found, cut);
}

fn is_mark(c: char) -> bool {
    matches!(c, '-' | '+')
}

fn main() {
    let text = "-ab+cd-ef+";
    let owned = String::from("+");
    let borrowed: &str = "-";
    let set = ['-', '+'];
    let marks: &[char] = &set[..];
    let tests: [fn(char) -> bool; 1] = [is_mark];

    all("char", text, vec![text.find('-'), text.rfind('-')], text.split('-').collect());
    all("&str", text, vec![text.find("+"), text.rfind("+")], text.split("+").collect());
    all("&String", text, vec![text.find(&owned), text.rfind(&owned)], text.split(&owned).collect());
    all("&&str", text, vec![text.find(&borrowed), text.rfind(&borrowed)], text.split(&borrowed).collect());
    all("[char; 2]", text, vec![text.find(set), text.rfind(set)], text.split(set).collect());
    all("&[char;2]", text, vec![text.find(&set), text.rfind(&set)], text.split(&set).collect());
    all("&[char]", text, vec![text.find(marks), text.rfind(marks)], text.split(marks).collect());
    all("fn", text, vec![text.find(is_mark), text.rfind(is_mark)], text.split(is_mark).collect());
    all("fn held", text, vec![text.find(tests[0]), text.rfind(tests[0])], text.split(tests[0]).collect());
    all("method", text, vec![text.find(char::is_alphabetic)], text.split(char::is_alphabetic).collect());
    all("closure", text, vec![text.find(|c| c == '+' || c == '-')], text.split(|c| c == '+').collect());

    // a test of a char may change what it holds
    let mut seen = 0;
    let mut third = |c: char| {
        seen += 1;
        c == '+' && seen > 4
    };
    println!("{:?}", text.find(&mut third));
    let boxed: Box<dyn Fn(char) -> bool> = Box::new(|c| c > 'c');
    println!("{:?} {:?}", text.find(&boxed), text.contains(boxed));
    println!("{}", seen);

    println!("{:?}", text.trim_matches(marks));
    println!("{:?}", text.trim_start_matches(is_mark));
    println!("{:?}", text.trim_end_matches(&owned));
    println!("{:?} {:?}", text.strip_prefix(borrowed), text.strip_suffix(&set));
    println!("{:?} {:?}", text.split_once(&owned), text.rsplit_once(is_mark));
    println!("{:?}", text.rsplit(marks).collect::<Vec<_>>());
    println!("{:?}", text.splitn(2, &owned).collect::<Vec<_>>());
    println!("{:?}", text.matches(&set).collect::<Vec<_>>());
    println!("{}", text.replace(marks, " "));
    println!("{} {} {}", text.contains(&owned), text.starts_with(&set), text.ends_with(is_mark));
}
