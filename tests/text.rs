// Strings and chars.
fn is_palindrome(text: &str) -> bool {
    let letters: Vec<char> = text.chars().filter(|c| c.is_alphanumeric()).map(|c| c.to_ascii_lowercase()).collect();
    let n = letters.len();
    for i in 0..n / 2 {
        if letters[i] != letters[n - 1 - i] {
            return false;
        }
    }
    true
}

fn caesar(text: &str, shift: u8) -> String {
    let mut out = String::new();
    for c in text.chars() {
        if c.is_ascii_lowercase() {
            out.push((((c as u8 - b'a') + shift) % 26 + b'a') as char);
        } else if c.is_ascii_uppercase() {
            out.push((((c as u8 - b'A') + shift) % 26 + b'A') as char);
        } else {
            out.push(c);
        }
    }
    out
}

fn word_lengths(text: &str) -> Vec<(String, usize)> {
    let mut out = Vec::new();
    for word in text.split_whitespace() {
        let clean: String = word.chars().filter(|c| c.is_alphabetic()).collect();
        if !clean.is_empty() {
            let n = clean.len();
            out.push((clean, n));
        }
    }
    out
}

fn run_length(text: &str) -> String {
    let mut out = String::new();
    let chars: Vec<char> = text.chars().collect();
    let mut i = 0;
    while i < chars.len() {
        let mut j = i;
        while j < chars.len() && chars[j] == chars[i] {
            j += 1;
        }
        out.push_str(&format!("{}{}", j - i, chars[i]));
        i = j;
    }
    out
}

fn title_case(text: &str) -> String {
    let mut words = Vec::new();
    for word in text.split(' ') {
        let mut chars = word.chars();
        match chars.next() {
            Some(first) => {
                let rest: String = chars.collect();
                words.push(format!("{}{}", first.to_uppercase(), rest.to_lowercase()));
            }
            None => words.push(String::new()),
        }
    }
    words.join(" ")
}

fn main() {
    for text in ["A man, a plan, a canal: Panama", "hello", "", "Was it a car or a cat I saw?"] {
        println!("{:?} -> {}", text, is_palindrome(text));
    }
    let secret = caesar("Hello, World!", 3);
    println!("{} / {}", secret, caesar(&secret, 23));
    println!("{:?}", word_lengths("the quick, brown fox -- jumps!"));
    println!("{}", run_length("aaabccddddd"));
    println!("{}", title_case("the qUICK brown  fox"));

    let s = String::from("héllo wörld");
    println!("{} {} {}", s.len(), s.chars().count(), s.to_uppercase());
    println!("{:?} {:?}", s.find('w'), s.find("xyz"));
    println!("{} {} {}", s.starts_with("hé"), s.ends_with("ld"), s.contains("lo w"));
    println!("{:?}", s.split(' ').collect::<Vec<&str>>());
    println!("{:?}", "a,b,,c".split(',').collect::<Vec<&str>>());
    println!("{:?}", "  padded\t\n".trim());
    println!("{:?} {:?}", "xxabcxx".trim_start_matches('x'), "xxabcxx".trim_end_matches('x'));
    println!("{}", "one two three".replace("two", "2"));
    println!("{:?}", "line one\nline two\n\nline four".lines().collect::<Vec<&str>>());
    println!("{}", "abc".repeat(3));
    println!("{:?}", "hello".chars().rev().collect::<String>());
    println!("{:?}", "hello".char_indices().filter(|(i, _)| i % 2 == 0).map(|(_, c)| c).collect::<Vec<char>>());
    println!("{:?} {:?}", "hello".chars().nth(1), "hello".chars().last());
    println!("{:?}", "Hello World".bytes().filter(|b| b.is_ascii_uppercase()).count());
    println!("{} {}", &s[0..1], &s[7..]);
    println!("{:?}", "a-b_c".split(|c: char| c == '-' || c == '_').collect::<Vec<&str>>());
    println!("{:?}", "k=v=w".split_once('='));
    println!("{:?} {:?}", "42".parse::<u8>().ok(), "x".parse::<u8>().ok());

    let mut built = String::with_capacity(16);
    built.push('a');
    built.push_str("bc");
    built += "de";
    built.insert(0, '>');
    println!("{} {}", built, built.len());
    println!("{:?}", built.pop());
    built.truncate(2);
    println!("{:?} {}", built, built.is_empty());
    built.clear();
    println!("{:?} {}", built, built.is_empty());

    println!("{} {} {}", 'a' < 'b', "apple" < "banana", "Zebra" < "apple");
    println!("{} {}", 'z' as u8 - b'a', ('a' as u8 + 5) as char);
    println!("{:?} {:?} {:?}", '7'.to_digit(10), 'f'.to_digit(16), 'g'.to_digit(16));
    println!("{:?} {:?}", std::char::from_digit(7, 10), char::from_u32(0x41));
    println!("{} {} {}", 'ß'.is_alphabetic(), '9'.is_numeric(), ' '.is_whitespace());
    println!("{} {}", 'a'.to_ascii_uppercase(), 'Q'.to_ascii_lowercase());
    let mut words = vec!["pear", "Apple", "fig", "banana"];
    words.sort();
    println!("{:?}", words);
    words.sort_by_key(|w| w.len());
    println!("{:?}", words);
    println!("{}", words.concat());
    println!("{:?}", format!("{:?}", "quote\"d\ttab\\"));

    // a method that changes the text it is called on is given that text once,
    // whatever was done to come by it
    let mut timber = vec![String::from("ash"), String::from("birch"), String::from("cedar")];
    timber.pop().unwrap().make_ascii_uppercase();
    let mut felled = 0;
    let mut next = || {
        felled += 1;
        String::from("Oak")
    };
    next().make_ascii_lowercase();
    println!("{:?} {}", timber, felled);
    timber[0].make_ascii_uppercase();
    if let Some(last) = timber.last_mut() {
        last.make_ascii_uppercase();
        last.make_ascii_lowercase();
        last.push('!');
    }
    println!("{:?}", timber);
}
