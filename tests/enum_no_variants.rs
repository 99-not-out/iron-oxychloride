// An enum with no variants has no values. A function can still say that it
// takes one, or hands one back: it is how a program says "this cannot
// happen", and the code that says so has to compile.

#[derive(Debug)]
enum Never {}

impl Never {
    fn weight(&self) -> u32 {
        match *self {}
    }
}

fn absurd(never: Never) -> u8 {
    match never {}
}

fn sure<T>(outcome: Result<T, Never>) -> T {
    match outcome {
        Ok(value) => value,
        Err(never) => match never {},
    }
}

fn counted(found: Option<Never>) -> u32 {
    match found {
        Some(never) => never.weight(),
        None => 0,
    }
}

struct Berth {
    hull: u16,
    wreck: Option<Never>,
}

fn sound(depths: &[u8]) -> Result<u32, Never> {
    let mut all = 0;
    for depth in depths {
        all += *depth as u32;
    }
    Ok(all)
}

fn main() {
    let give_up: fn(Never) -> u8 = absurd;
    let berth = Berth { hull: 12, wreck: None };
    println!("{} {}", sure(sound(&[3, 4, 5])), sure::<&str>(Ok("moored")));
    println!("{} {} {:?}", counted(None), berth.hull, berth.wreck);
    let ways: Vec<fn(Never) -> u8> = vec![give_up, absurd];
    let nobody: Vec<Never> = Vec::new();
    println!("{} {} {}", ways.len(), nobody.len(), std::mem::size_of::<Never>());
}
