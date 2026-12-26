// A struct can be named, and a field of it not: so it cannot be made by
// someone who may not name every field of it, nor taken apart.

mod belfry {
    pub struct Tenor {
        pub note: char,
        weight: u32,
    }

    pub struct Peal {
        bells: Vec<Tenor>,
        pub name: &'static str,
    }

    pub fn peal() -> Peal {
        Peal { bells: Vec::new(), name: "plain bob" }
    }

    pub fn cast() -> Tenor {
        Tenor { note: 'e', weight: 700 }
    }

    pub mod ringers {
        // (the module above this one is no stranger to it)
        pub fn recast(old: super::Tenor) -> super::Tenor {
            let super::Tenor { weight, .. } = old;
            super::Tenor { note: 'f', weight: weight - 50 }
        }
    }
}

fn a_private_field_is_given() -> belfry::Tenor {
    belfry::Tenor { note: 'c', weight: 1 }
}

fn a_private_field_is_taken_out(tenor: belfry::Tenor) -> u32 {
    let belfry::Tenor { weight, .. } = tenor;
    weight
}

fn private_fields_are_left_to_another(old: belfry::Peal) -> belfry::Peal {
    belfry::Peal { name: "grandsire", ..old }
}

fn a_private_field_is_matched(tenor: &belfry::Tenor) -> bool {
    match tenor {
        belfry::Tenor { weight: 700, .. } => true,
        _ => false,
    }
}

fn main() {
    let tenor = belfry::ringers::recast(belfry::cast());
    println!("{} {}", tenor.note, belfry::peal().name);
}
