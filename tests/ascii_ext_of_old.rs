// The trait that had these methods before the types themselves did: a `use` of
// it is still written, and what is called is the type's own.
#[allow(deprecated, unused_imports)]
use std::ascii::AsciiExt;

#[allow(deprecated)]
fn plain<T: AsciiExt + ?Sized>(_: &T) -> &'static str {
    "has it"
}

fn main() {
    println!("{} {}", "fore".to_ascii_uppercase(), "mât".is_ascii());
    println!("{}", b'Q'.to_ascii_lowercase() as char);
    println!("{} {}", plain("aft"), plain(&[7_u8][..]));
}
