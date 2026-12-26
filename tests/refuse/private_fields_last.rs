// Who may name the fields of a struct that is being made is the last thing
// rustc looks into: it says nothing of that while the program is wrong in
// some other way, here a value that is used after it has gone.

mod strongroom {
    pub struct Deed {
        pub parish: String,
        seal: u16,
    }

    pub fn drawn(parish: &str) -> Deed {
        Deed { parish: parish.to_string(), seal: 7 }
    }
}

fn forged(parish: String) -> strongroom::Deed {
    strongroom::Deed { parish, seal: 1 }
}

fn read_twice(deed: strongroom::Deed) -> usize {
    let kept = deed.parish;
    kept.len() + deed.parish.len()
}

fn main() {
    let deed = forged(String::from("Ashby"));
    println!("{}", read_twice(deed) + strongroom::drawn("Thorpe").parish.len());
}
