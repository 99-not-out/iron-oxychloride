// A `?` of which nothing says what it gives: there is no value then, and
// the function that was called is for that.

#[derive(Debug)]
struct Unknown(String);

fn unknown<T>(name: &str) -> Result<T, Unknown> {
    Err(Unknown(format!("no field `{name}`")))
}

fn nothing<T>() -> Option<T> {
    None
}

fn checked(names: &[&str]) -> Result<usize, Unknown> {
    for name in names {
        if name.starts_with('_') {
            unknown(name)?;
        }
    }
    Ok(names.len())
}

fn kept(name: &str) -> Result<usize, Unknown> {
    if name.is_empty() {
        return Ok(0);
    }
    let _field = unknown(name)?;
    Ok(1)
}

fn main() {
    println!(
        "{:?} {:?}",
        checked(&["bow", "stern"]),
        checked(&["bow", "_keel"])
    );
    println!("{:?} {:?}", kept(""), kept("mast"));
    let first = |ready: bool| {
        if !ready {
            nothing()?;
        }
        Some(1)
    };
    println!("{:?} {:?}", first(true), first(false));
}
