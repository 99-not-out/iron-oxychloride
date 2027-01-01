// `From` for a reference: a part of a text or of a row is made from what says
// which part it is. And what `Arc::from` makes, handed over as a function.

use std::ops::Range;
use std::rc::Rc;
use std::sync::Arc;

#[derive(Clone, Copy)]
struct Found<'t> {
    text: &'t str,
    from: usize,
    to: usize,
}

impl<'t> From<Found<'t>> for &'t str {
    fn from(found: Found<'t>) -> &'t str {
        &found.text[found.from..found.to]
    }
}
impl<'t> From<Found<'t>> for &'t [u8] {
    fn from(found: Found<'t>) -> &'t [u8] {
        found.text[found.from..found.to].as_bytes()
    }
}
impl<'t> From<Found<'t>> for Range<usize> {
    fn from(found: Found<'t>) -> Range<usize> {
        found.from..found.to
    }
}

#[derive(Debug)]
struct Gull(u8);
struct Flock(Vec<Gull>);
#[derive(Debug)]
struct Nobody;

impl<'a> TryFrom<&'a Flock> for &'a Gull {
    type Error = Nobody;
    fn try_from(flock: &'a Flock) -> Result<&'a Gull, Nobody> {
        flock.0.first().ok_or(Nobody)
    }
}
impl<'a> From<&'a mut Flock> for &'a mut Vec<Gull> {
    fn from(flock: &'a mut Flock) -> &'a mut Vec<Gull> {
        &mut flock.0
    }
}

fn show<'a>(text: impl Into<&'a str>) -> String {
    format!("[{}]", text.into())
}

fn length(name: Option<Arc<str>>) -> usize {
    name.map_or(0, |name| name.len())
}

fn main() {
    let found = Found {
        text: "the tern",
        from: 4,
        to: 8,
    };
    let text: &str = found.into();
    let bytes: &[u8] = found.into();
    println!("{text} {bytes:?} {}", <&str>::from(found));
    println!("{:?} {} {}", Range::from(found), show(found), show("gull"));
    println!(
        "{:?}",
        [found, found]
            .into_iter()
            .map(Into::into)
            .collect::<Vec<&str>>()
    );

    let mut flock = Flock(vec![Gull(2)]);
    let first: Result<&Gull, Nobody> = (&flock).try_into();
    println!("{first:?}");
    let all: &mut Vec<Gull> = (&mut flock).into();
    all.clear();
    println!("{:?} {}", <&Gull>::try_from(&flock), Gull(1).0);

    println!(
        "{} {}",
        length(Some("abc").map(Arc::from)),
        length(None::<&str>.map(Arc::from))
    );
    let boxed: Option<Box<str>> = Some("x").map(Box::from);
    let row: Option<Rc<[i32]>> = Some(vec![1, 2]).map(Rc::from);
    println!("{boxed:?} {row:?}");

    // (`unwrap_unchecked`, of what is known to be there)
    let (there, done) = (Some(4), Ok::<u8, Nobody>(5));
    println!("{}", unsafe {
        there.unwrap_unchecked() + done.unwrap_unchecked() as i32
    });
    println!("{:?}", unsafe {
        Err::<u8, _>(Nobody).unwrap_err_unchecked()
    });
}
