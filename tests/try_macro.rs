// edition:2015
// try!(e) is how `e?` was written before Rust 2018, when `try` became a keyword.

#[derive(Debug)]
enum Fault {
    Unmarked,
    Heavy(u32),
}

#[derive(Debug)]
struct Refused {
    at_berth: u8,
    why: Fault,
}

fn weigh(label: &str) -> Result<u32, Fault> {
    if label.is_empty() {
        return Err(Fault::Unmarked);
    }
    let kilos = label.len() as u32 * 20;
    if kilos > 100 { Err(Fault::Heavy(kilos)) } else { Ok(kilos) }
}

// the first load that cannot be weighed ends the loop, and the function with it
fn hoist(labels: &[&str]) -> Result<u32, Fault> {
    let mut total = 0;
    for label in labels {
        total += try!(weigh(label));
    }
    Ok(total)
}

impl From<Fault> for Refused {
    fn from(why: Fault) -> Refused {
        Refused { at_berth: 4, why: why }
    }
}

// like `?`, it turns the error into the one this function returns
fn manifest(labels: &[&str]) -> Result<String, Refused> {
    let total = try!(hoist(labels),);
    Ok(format!("{} loads, {} kg", labels.len(), total))
}

fn main() {
    println!("{:?}", hoist(&["tea", "salt"]));
    println!("{:?}", hoist(&["tea", "", "salt"]));
    println!("{:?}", hoist(&["tea", "anchor"]));
    println!("{:?}", manifest(&["oats", "rye"]));
    println!("{:?}", manifest(&["oats", "millstone"]));
}
