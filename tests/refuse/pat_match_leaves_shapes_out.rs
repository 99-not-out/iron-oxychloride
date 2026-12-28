// What a `match` leaves out of an enum, a struct, a tuple, an `Option` or a
// `Result`, rustc names as the pattern that would take it: the variant by
// its path, a struct with the fields that matter and `..` for the rest, `_`
// where anything at all is left out. Where some variants are not mentioned
// at all, only those are named, whatever else is missing among the ones that
// are; where all are mentioned, each is gone into. A constant in a pattern
// stands for its value. Every function here is refused once;
// pat_match_leaves_shapes_out.expected says where, and with what words.

#[derive(Clone, Copy, PartialEq, Eq)]
enum Sail {
    Jib,
    Main,
    Mizzen,
    Spinnaker,
    Storm,
}

enum Cargo {
    Empty,
    Crates(u8),
    Bulk { tonnes: u32, wet: bool },
    Passengers(u8, bool),
}

struct Mooring {
    berth: u8,
    paid: bool,
}

struct Fix(i32, bool);

struct Buoy;

enum Tree<T> {
    Leaf(T),
    Fork(Box<Tree<T>>, Box<Tree<T>>),
}

mod chart {
    pub enum Mark {
        Rock,
        Wreck(u8),
    }

    pub struct Depth {
        pub fathoms: u8,
    }
}

const SET: Sail = Sail::Jib;
const HOME: Option<u8> = Some(3);
const ORIGIN: (bool, u8) = (true, 7);

fn hoist(sail: Sail) -> u8 {
    match sail {
        Sail::Jib => 1,
        Sail::Main => 2,
    }
}

fn reef(sail: Sail) -> u8 {
    match sail {
        Sail::Mizzen => 1,
    }
}

fn weigh(cargo: Cargo) -> u32 {
    match cargo {
        Cargo::Empty => 0,
        Cargo::Crates(n) => n as u32,
    }
}

fn stow(cargo: Cargo) -> u32 {
    match cargo {
        Cargo::Empty => 0,
        Cargo::Crates(0) => 1,
        Cargo::Bulk { tonnes: 0, .. } => 2,
        Cargo::Bulk { wet: true, .. } => 3,
        Cargo::Passengers(_, true) => 4,
        Cargo::Passengers(0, false) => 5,
    }
}

fn dues(mooring: Mooring) -> u8 {
    match mooring {
        Mooring { berth: 0, paid: true } => 1,
        Mooring { berth: 1..=5, paid: false } => 2,
    }
}

fn arrears(mooring: Mooring) -> u8 {
    match mooring {
        Mooring { berth: 0, paid: true } => 1,
        Mooring { berth: _, paid: false } => 2,
    }
}

fn plot(fix: Fix) -> u8 {
    match fix {
        Fix(0, _) => 1,
    }
}

fn sight(pair: (Sail, bool)) -> u8 {
    match pair {
        (Sail::Main, true) => 1,
        (Sail::Jib, false) => 2,
    }
}

fn lights(pair: (bool, bool)) -> u8 {
    match pair {
        (true, false) => 1,
        (false, true) => 2,
    }
}

fn nested(pair: ((bool, u8), bool)) -> u8 {
    match pair {
        ((true, _), false) => 1,
        ((false, 1..), _) => 2,
    }
}

fn berth(found: Option<u8>) -> u8 {
    match found {
        Some(n) => n,
    }
}

fn pilot(found: Option<Sail>) -> u8 {
    match found {
        None => 0,
        Some(Sail::Jib) => 1,
        Some(Sail::Main) => 2,
    }
}

fn log(entry: Result<u8, bool>) -> u8 {
    match entry {
        Ok(3) => 1,
        Err(true) => 2,
    }
}

fn lookout(found: &Option<bool>) -> u8 {
    match found {
        Some(true) => 1,
        None => 2,
    }
}

fn relieved(found: &mut Option<bool>) -> u8 {
    match found {
        Some(_) => 1,
    }
}

fn twice_lent(found: &&Option<bool>) -> u8 {
    match found {
        Some(_) => 1,
    }
}

fn by_hand(found: &Option<bool>) -> u8 {
    match found {
        &Some(false) => 1,
        &None => 2,
    }
}

fn through(found: &Option<bool>) -> u8 {
    match *found {
        Some(_) => 1,
    }
}

fn ashore(pair: (&Sail, u8)) -> u8 {
    match pair {
        (Sail::Jib, _) => 1,
        (_, 0) => 2,
    }
}

fn prune(tree: Tree<bool>) -> u8 {
    match tree {
        Tree::Fork(_, _) => 1,
    }
}

fn mark(mark: chart::Mark) -> u8 {
    match mark {
        chart::Mark::Rock => 1,
    }
}

fn sound(depth: chart::Depth) -> u8 {
    match depth {
        chart::Depth { fathoms: 0 } => 1,
    }
}

fn trim(sail: Sail) -> u8 {
    match sail {
        SET => 1,
        Sail::Main => 2,
    }
}

fn harbour(found: Option<u8>) -> u8 {
    match found {
        HOME => 1,
    }
}

fn start(pair: (bool, u8)) -> u8 {
    match pair {
        ORIGIN => 1,
    }
}

fn becalmed(sail: Sail, hours: u8) -> u8 {
    match sail {
        Sail::Jib if hours > 2 => 1,
        Sail::Storm => 2,
        _ if hours > 9 => 3,
    }
}

fn moored(mooring: Mooring, late: bool) -> u8 {
    match mooring {
        m if late => m.berth,
    }
}

fn fixed(fix: Fix, late: bool) -> u8 {
    match fix {
        _ if late => 1,
    }
}

fn afloat(buoy: Buoy, late: bool) -> u8 {
    match buoy {
        _ if late => 1,
    }
}

fn paired(pair: (u8, Sail), late: bool) -> u8 {
    match pair {
        _ if late => 1,
    }
}

fn nothing(unit: (), late: bool) -> u8 {
    match unit {
        _ if late => 1,
    }
}

fn single(one: (u8,)) -> u8 {
    match one {
        (0,) => 1,
    }
}

fn no_arms(sail: Sail) -> u8 {
    match sail {}
}

fn no_arms_lent(sail: &Sail) -> u8 {
    match sail {}
}

fn no_arms_number(count: u8) -> u8 {
    match count {}
}

fn no_arms_pair(pair: (bool, Sail)) -> u8 {
    match pair {}
}

fn in_a_closure(sail: Sail) -> u8 {
    let pick = |s: Sail| match s {
        Sail::Storm => 1,
        Sail::Jib | Sail::Main => 2,
    };
    pick(sail)
}

fn either(pair: (bool, Option<u8>)) -> u8 {
    match pair {
        (true, _) | (false, Some(0)) => 1,
    }
}

fn main() {
    println!("{}", hoist(Sail::Jib));
    println!("{}", reef(Sail::Mizzen));
    println!("{}", weigh(Cargo::Empty));
    println!("{}", stow(Cargo::Empty));
    println!("{}", dues(Mooring { berth: 0, paid: true }));
    println!("{}", arrears(Mooring { berth: 0, paid: true }));
    println!("{}", plot(Fix(0, true)));
    println!("{}", sight((Sail::Main, true)));
    println!("{}", lights((true, false)));
    println!("{}", nested(((true, 0), false)));
    println!("{}", berth(Some(1)));
    println!("{}", pilot(None));
    println!("{}", log(Ok(3)));
    println!("{}", lookout(&None));
    println!("{}", relieved(&mut Some(true)));
    println!("{}", twice_lent(&&Some(true)));
    println!("{}", by_hand(&None));
    println!("{}", through(&Some(true)));
    println!("{}", ashore((&Sail::Jib, 0)));
    println!("{}", prune(Tree::Fork(Box::new(Tree::Leaf(true)), Box::new(Tree::Leaf(false)))));
    println!("{}", mark(chart::Mark::Rock));
    println!("{}", sound(chart::Depth { fathoms: 0 }));
    println!("{}", trim(Sail::Jib));
    println!("{}", harbour(Some(3)));
    println!("{}", start((true, 7)));
    println!("{}", becalmed(Sail::Storm, 0));
    println!("{}", moored(Mooring { berth: 4, paid: true }, true));
    println!("{}", fixed(Fix(1, true), true));
    println!("{}", afloat(Buoy, true));
    println!("{}", paired((1, Sail::Jib), true));
    println!("{}", nothing((), true));
    println!("{}", single((0,)));
    println!("{}", no_arms(Sail::Jib));
    println!("{}", no_arms_lent(&Sail::Jib));
    println!("{}", no_arms_number(0));
    println!("{}", no_arms_pair((true, Sail::Jib)));
    println!("{}", in_a_closure(Sail::Storm));
    println!("{}", either((true, None)));
    let _ = chart::Mark::Wreck(1);
}
