use proc_macro::{Delimiter, Group, Ident, Literal, Punct, Spacing, Span, TokenStream, TokenTree};
use std::fmt::Debug;
use std::panic::catch_unwind;

/// The text of a value's `Debug` with what it says of places taken out.
fn shown(value: impl Debug) -> String {
    let text = format!("{value:?}");
    let mut out = String::new();
    let mut rest = text.as_str();
    while let Some(at) = rest.find(", span: #") {
        out.push_str(&rest[..at]);
        rest = &rest[at..];
        rest = &rest[rest.find(')').unwrap() + 1..];
    }
    out + rest
}

fn caught(name: &str, make: impl Fn() -> String + std::panic::UnwindSafe, out: &mut String) {
    let said = catch_unwind(make).unwrap_or_else(|why| match why.downcast::<String>() {
        Ok(why) => format!("panics: {why}"),
        Err(_) => "panics".to_string(),
    });
    out.push_str(&format!("{name}: {said}\n"));
}

pub fn all() -> String {
    std::panic::set_hook(Box::new(|_| {}));
    let mut out = String::new();
    for text in [
        "a.b(c)", "{a;}", "{ }", "x::<Y>()", "&'a mut T", "#[a] fn f() -> u8 { 1 }", "a=>b",
        "a = > b", "-1", "1.5e3", "'x' 'y", "(", ")", "r#type _ self", "a /* c */ b",
        "b'a' c\"z\" r#\"q\"#", "", "a,b", "!x", "a!(b)", "$x", "x..=y", "if a{b}else{c}",
        "'a: loop{}", "1.", "1..2", "x.0", "é", "a >>= b", "|| a && b", "/// it's \"so\"\nfn",
        "//! inner\n", "a+=-1", "a+ =b", "Vec<Vec<u8>>", "..", "...", "x ? . y", "<-", "'static+",
    ] {
        match text.parse::<TokenStream>() {
            Ok(stream) => {
                let again: TokenStream = stream.clone().into_iter().collect();
                out += &format!("{text:?}: [{again}] {}\n", shown(stream));
            }
            Err(why) => out += &format!("{text:?}: {why} {why:?}\n"),
        }
    }
    for text in [
        "1", "-1", "- 1", "1u8", "-1.5f32", "x", "\"a\\n\"", "'c'", "b'c'", "b\"c\"", "1 2", "",
        "true", "r\"x\"", "r##\"x\"##", "'a", "-x", "1_000", "0xff_u8", "0b11", " 1", "1 ", "c\"x\"",
        "1e3", "2.0", "3f64", "br\"b\"", "-\"a\"",
    ] {
        match text.parse::<Literal>() {
            Ok(literal) => out += &format!("{text:?}: {literal} {}\n", shown(literal.clone())),
            Err(why) => out += &format!("{text:?}: {why}\n"),
        }
    }
    for text in ["a", "_", "r#a", "3x", "", "a b", "self", "Self", "é", "'a", "true", "a-b", "fn"] {
        caught(text, move || shown(Ident::new(text, Span::call_site())), &mut out);
        caught(text, move || Ident::new_raw(text, Span::call_site()).to_string(), &mut out);
    }
    for c in ['+', '\'', '#', 'a', '(', '"', '_', '~', '\\'] {
        caught("sign", move || shown(Punct::new(c, Spacing::Joint)), &mut out);
    }
    for x in [1.0f64, 1.5, -2.0, 1e30, 1e-7, 0.1, f64::MAX] {
        out += &format!("{} {} ", Literal::f64_unsuffixed(x), Literal::f64_suffixed(x));
    }
    for x in [1.0f32, -0.25, 3.4e10] {
        out += &format!("{} {} ", Literal::f32_unsuffixed(x), Literal::f32_suffixed(x));
    }
    caught("\nnan", || Literal::f64_unsuffixed(f64::NAN).to_string(), &mut out);
    caught("inf", || Literal::f32_suffixed(f32::NEG_INFINITY).to_string(), &mut out);
    let whole = [
        Literal::u8_suffixed(3),
        Literal::u64_unsuffixed(u64::MAX),
        Literal::i128_unsuffixed(-3),
        Literal::usize_suffixed(9),
        Literal::i8_suffixed(-1),
        Literal::isize_unsuffixed(-8),
        Literal::string("a\"b'c\n\té\u{200b}\\\0\u{7f}\x1b"),
        Literal::string("\r${x}e\u{301}"),
        Literal::string("\u{301}"),
        Literal::string(""),
        Literal::byte_string(b"a\"b'\n\0\xff\\\r\t"),
        Literal::byte_character(b'\''),
        Literal::byte_character(b'"'),
        Literal::byte_character(200),
        Literal::c_string(c"a\"b'\n\xff\\é"),
    ];
    for literal in &whole {
        out += &format!("{literal} {}\n", shown(literal));
    }
    for c in ['a', '\'', '"', '\n', 'é', '\0', '\\', '\u{301}', '\u{200b}'] {
        out += &format!("{} ", Literal::character(c));
    }
    for delimiter in [Delimiter::Brace, Delimiter::Bracket, Delimiter::Parenthesis, Delimiter::None] {
        let (full, empty) = ("a b".parse().unwrap(), TokenStream::new());
        let (full, empty) = (Group::new(delimiter, full), Group::new(delimiter, empty));
        out += &format!("\n[{full}] [{empty}] {}", shown(full.clone()));
    }
    let mut stream = TokenStream::new();
    out += &format!("\n{} {stream:?} [{stream}]", stream.is_empty());
    stream.extend("a b".parse::<TokenStream>());
    stream.extend([Punct::new('+', Spacing::Joint), Punct::new('=', Spacing::Alone)]);
    stream.extend([Literal::u8_unsuffixed(1)]);
    let mut trees = stream.clone().into_iter();
    out += &format!("\n{stream} {:?}", trees.size_hint());
    trees.next();
    let rest: Vec<String> = trees.map(|tree| format!("{tree} {}", shown(tree.clone()))).collect();
    out += &format!("\n{rest:?}");
    let name = Ident::new_raw("type", Span::mixed_site());
    out += &format!("\n{name} {}", name.to_string() == "r#type");
    let sign = Punct::new(';', Spacing::Alone);
    out += &format!("\n{} {}", sign == ';', ',' == sign);
    let several: TokenStream = vec!["a".parse::<TokenStream>().unwrap(), stream].into_iter().collect();
    let first = several.clone().into_iter().next();
    out += &format!("\n{several} {}", matches!(first, Some(TokenTree::Ident(_))));
    out += &format!("\n{}", proc_macro::is_available());
    let _ = std::panic::take_hook();
    out
}
