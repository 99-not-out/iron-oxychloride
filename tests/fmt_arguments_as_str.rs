// A format with nothing in it to work out is the text that it is.
use std::borrow::Cow;
use std::fmt::Arguments;

fn told(what: Arguments<'_>) -> Cow<'static, str> {
    match what.as_str() {
        Some(text) => Cow::Borrowed(text),
        None => Cow::Owned(what.to_string()),
    }
}

fn main() {
    let depth = std::env::args().count() as u32 + 3;
    for what in [
        told(format_args!("aground")),
        told(format_args!("")),
        told(format_args!("{depth} ft")),
    ] {
        println!("{} {what:?}", matches!(what, Cow::Borrowed(_)));
    }
}
