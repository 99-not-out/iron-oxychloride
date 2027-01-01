// An enum of many variants, some with something in them and some without. Which
// one a value is may be asked in one go, and not one after another.

#[derive(Debug, Clone, PartialEq)]
enum Part {
    Anchor { size: u32, of: String },
    Bollard(u32),
    Capstan(u32),
    Davit { size: u32, of: String },
    Ensign(u32),
    Fairlead(u32),
    Gangway { size: u32, of: String },
    Halyard(u32),
    Jib(u32),
    Keel { size: u32, of: String },
    Lanyard(u32),
    Mast(u32),
    Nacelle { size: u32, of: String },
    Oar(u32),
    Painter(u32),
    Quay { size: u32, of: String },
    Rudder(u32),
    Sextant(u32),
    Tiller { size: u32, of: String },
    Upperdeck(u32),
    Vang(u32),
    Winch { size: u32, of: String },
    Yard(u32),
    Ballast(u32),
    Cleat { size: u32, of: String },
    Dodger(u32),
    Forestay(u32),
    Gaff { size: u32, of: String },
    Hatch(u32),
    Jackstay(u32),
    Idle,
    Lost,
    Sunk,
    Towed,
    Moored,
    Aground,
}

impl Part {
    fn size(&self) -> u32 {
        match self {
            Part::Anchor { size: n, .. } => n + 0,
            Part::Bollard(n) => n + 1,
            Part::Capstan(n) => n + 2,
            Part::Davit { size: n, .. } => n + 3,
            Part::Ensign(n) => n + 4,
            Part::Fairlead(n) => n + 5,
            Part::Gangway { size: n, .. } => n + 6,
            Part::Halyard(n) => n + 7,
            Part::Jib(n) => n + 8,
            Part::Keel { size: n, .. } => n + 9,
            Part::Lanyard(n) => n + 10,
            Part::Mast(n) => n + 11,
            Part::Nacelle { size: n, .. } => n + 12,
            Part::Oar(n) => n + 13,
            Part::Painter(n) => n + 14,
            Part::Quay { size: n, .. } => n + 15,
            Part::Rudder(n) => n + 16,
            Part::Sextant(n) => n + 17,
            Part::Tiller { size: n, .. } => n + 18,
            Part::Upperdeck(n) => n + 19,
            Part::Vang(n) => n + 20,
            Part::Winch { size: n, .. } => n + 21,
            Part::Yard(n) => n + 22,
            Part::Ballast(n) => n + 23,
            Part::Cleat { size: n, .. } => n + 24,
            Part::Dodger(n) => n + 25,
            Part::Forestay(n) => n + 26,
            Part::Gaff { size: n, .. } => n + 27,
            Part::Hatch(n) => n + 28,
            Part::Jackstay(n) => n + 29,
            Part::Idle => 100,
            Part::Lost => 101,
            Part::Sunk | Part::Towed => 102,
            Part::Moored => 103,
            Part::Aground => 104,
        }
    }

    // (and what is left over is found for both kinds)
    fn word(&self) -> String {
        let word = match self {
            Part::Anchor { size: _, .. } => "anchor",
            Part::Bollard(_) => "bollard",
            Part::Capstan(_) => "capstan",
            Part::Davit { size: _, .. } => "davit",
            Part::Ensign(_) => "ensign",
            Part::Fairlead(_) => "fairlead",
            Part::Gangway { size: _, .. } => "gangway",
            Part::Halyard(_) => "halyard",
            Part::Jib(_) => "jib",
            Part::Keel { size: _, .. } => "keel",
            Part::Lanyard(_) => "lanyard",
            Part::Mast(_) => "mast",
            Part::Nacelle { size: _, .. } => "nacelle",
            Part::Oar(_) => "oar",
            Part::Painter(_) => "painter",
            Part::Quay { size: _, .. } => "quay",
            Part::Rudder(_) => "rudder",
            Part::Sextant(_) => "sextant",
            Part::Tiller { size: _, .. } => "tiller",
            Part::Upperdeck(_) => "upperdeck",
            Part::Vang(_) => "vang",
            Part::Winch { size: _, .. } => "winch",
            Part::Idle => "idle",
            Part::Lost | Part::Sunk => "gone",
            other => return format!("other {}", other.size()),
        };
        word.to_uppercase()
    }

    fn is_odd(&self) -> bool {
        matches!(
            self,
            Part::Anchor { size: _, .. }
                | Part::Bollard(_)
                | Part::Davit { size: _, .. }
                | Part::Ensign(_)
                | Part::Fairlead(_)
                | Part::Gangway { size: _, .. }
                | Part::Jib(_)
                | Part::Keel { size: _, .. }
                | Part::Lanyard(_)
                | Part::Mast(_)
                | Part::Oar(_)
                | Part::Painter(_)
                | Part::Quay { size: _, .. }
                | Part::Rudder(_)
                | Part::Tiller { size: _, .. }
                | Part::Upperdeck(_)
                | Part::Vang(_)
                | Part::Winch { size: _, .. }
                | Part::Ballast(_)
                | Part::Cleat { size: _, .. }
                | Part::Dodger(_)
                | Part::Forestay(_)
                | Part::Hatch(_)
                | Part::Jackstay(_)
                | Part::Sunk
        )
    }

    // (one of many, and what it holds; then one that holds only if)
    fn some(&self) -> Option<u32> {
        match self {
            Part::Anchor { size: n, .. }
            | Part::Bollard(n)
            | Part::Capstan(n)
            | Part::Davit { size: n, .. }
            | Part::Ensign(n)
            | Part::Fairlead(n)
            | Part::Gangway { size: n, .. }
            | Part::Halyard(n)
            | Part::Jib(n)
            | Part::Keel { size: n, .. }
            | Part::Lanyard(n)
            | Part::Mast(n)
            | Part::Nacelle { size: n, .. }
            | Part::Oar(n)
            | Part::Painter(n)
            | Part::Quay { size: n, .. }
            | Part::Rudder(n)
            | Part::Sextant(n)
            | Part::Tiller { size: n, .. }
            | Part::Upperdeck(n) => Some(*n),
            Part::Yard(n) if *n > 3 => Some(n * 1000),
            Part::Moored => None,
            Part::Yard(_) => Some(0),
            _ => Some(1),
        }
    }

    fn grow(&mut self) {
        match self {
            Part::Anchor { size: n, .. } => *n += 1,
            Part::Bollard(n) => *n += 2,
            Part::Capstan(n) => *n += 3,
            Part::Davit { size: n, .. } => *n += 4,
            Part::Ensign(n) => *n += 5,
            Part::Fairlead(n) => *n += 6,
            Part::Gangway { size: n, .. } => *n += 7,
            Part::Halyard(n) => *n += 8,
            Part::Jib(n) => *n += 9,
            Part::Keel { size: n, .. } => *n += 10,
            Part::Lanyard(n) => *n += 11,
            Part::Mast(n) => *n += 12,
            Part::Nacelle { size: n, .. } => *n += 13,
            Part::Oar(n) => *n += 14,
            Part::Painter(n) => *n += 15,
            Part::Quay { size: n, .. } => *n += 16,
            Part::Rudder(n) => *n += 17,
            Part::Sextant(n) => *n += 18,
            Part::Jackstay(n) => *n *= 2,
            whole @ (Part::Idle | Part::Lost) => *whole = Part::Sunk,
            _ => {}
        }
    }
}

fn taken(part: Part) -> String {
    match part {
        Part::Anchor { of, size } => of + &size.to_string(),
        Part::Davit { of, size } => of + &size.to_string(),
        Part::Gangway { of, size } => of + &size.to_string(),
        Part::Keel { of, size } => of + &size.to_string(),
        Part::Nacelle { of, size } => of + &size.to_string(),
        Part::Quay { of, size } => of + &size.to_string(),
        Part::Tiller { of, size } => of + &size.to_string(),
        Part::Winch { of, size } => of + &size.to_string(),
        Part::Cleat { of, size } => of + &size.to_string(),
        Part::Gaff { of, size } => of + &size.to_string(),
        Part::Bollard(_) => String::from("B"),
        Part::Capstan(_) => String::from("C"),
        Part::Ensign(_) => String::from("E"),
        Part::Fairlead(_) => String::from("F"),
        Part::Halyard(_) => String::from("H"),
        Part::Jib(_) => String::from("J"),
        Part::Lanyard(_) => String::from("L"),
        Part::Mast(_) => String::from("M"),
        Part::Oar(_) => String::from("O"),
        Part::Painter(_) => String::from("P"),
        rest => format!("{rest:?}"),
    }
}

fn main() {
    let parts = vec![
        Part::Anchor {
            size: 0,
            of: "rohcna".to_string(),
        },
        Part::Bollard(7),
        Part::Capstan(3),
        Part::Davit {
            size: 10,
            of: "tivad".to_string(),
        },
        Part::Ensign(6),
        Part::Fairlead(2),
        Part::Gangway {
            size: 9,
            of: "yawgnag".to_string(),
        },
        Part::Halyard(5),
        Part::Jib(1),
        Part::Keel {
            size: 8,
            of: "leek".to_string(),
        },
        Part::Lanyard(4),
        Part::Mast(0),
        Part::Nacelle {
            size: 7,
            of: "ellecan".to_string(),
        },
        Part::Oar(3),
        Part::Painter(10),
        Part::Quay {
            size: 6,
            of: "yauq".to_string(),
        },
        Part::Rudder(2),
        Part::Sextant(9),
        Part::Tiller {
            size: 5,
            of: "rellit".to_string(),
        },
        Part::Upperdeck(1),
        Part::Vang(8),
        Part::Winch {
            size: 4,
            of: "hcniw".to_string(),
        },
        Part::Yard(0),
        Part::Ballast(7),
        Part::Cleat {
            size: 3,
            of: "taelc".to_string(),
        },
        Part::Dodger(10),
        Part::Forestay(6),
        Part::Gaff {
            size: 2,
            of: "ffag".to_string(),
        },
        Part::Hatch(9),
        Part::Jackstay(5),
        Part::Idle,
        Part::Lost,
        Part::Sunk,
        Part::Towed,
        Part::Moored,
        Part::Aground,
    ];
    for part in &parts {
        let mut grown = part.clone();
        grown.grow();
        println!(
            "{} {} {} {:?} {grown:?} {} {}",
            part.size(),
            part.word(),
            part.is_odd(),
            part.some(),
            grown == *part,
            taken(part.clone())
        );
    }
}
