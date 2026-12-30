// What a Result held instead is shown when its error is asked for and it has
// none.

#[derive(Debug)]
struct Cargo {
    crates: u32,
}

fn main() {
    let landed: Result<Cargo, String> = Ok(Cargo { crates: 12 });
    println!("{}", landed.is_ok());
    let lost = landed.unwrap_err();
    println!("{}", lost);
}
