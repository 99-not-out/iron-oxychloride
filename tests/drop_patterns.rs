// A pattern that takes part of a value takes just that part; the rest is dropped as usual.

struct Crate(&'static str);

impl Drop for Crate {
    fn drop(&mut self) {
        println!("  {} broken open", self.0);
    }
}

enum Slot {
    Loaded(Crate),
    Held(Crate, u32),
    Paired { top: Crate, bottom: Crate },
    Clear,
}

fn label(slot: Slot) -> &'static str {
    match slot {
        // either way, the crate is taken out of the slot
        Slot::Loaded(found) | Slot::Held(found, _) => {
            println!("  one crate: {}", found.0);
            found.0
        }
        Slot::Paired { top, .. } => {
            println!("  the top one: {}", top.0);
            "a pair"
        }
        Slot::Clear => "nothing",
    }
}

fn heavier(slot: &Slot) -> bool {
    // looking, not taking
    match slot {
        Slot::Paired { top: Crate(name), bottom: _ } | Slot::Held(Crate(name), 0..=9) => name.len() > 3,
        Slot::Held(found, 50..=99) | Slot::Loaded(found) => found.0.len() > 4,
        _ => false,
    }
}

fn unpack((first, second): (Crate, Crate), [low, high]: [Crate; 2]) -> usize {
    println!("  unpacking {} {} {} {}", first.0, second.0, low.0, high.0);
    first.0.len() + high.0.len()
}

fn first_of(row: [Crate; 3]) -> Crate {
    let [first, rest @ ..] = row;
    println!("  {} behind {}", rest.len(), first.0);
    first
}

fn last_of(row: [Crate; 3]) -> Crate {
    let [.., last] = row;
    last
}

fn doubled(weight: u32) -> u32 {
    weight * 2
}

fn loaded(weight: u32) -> &'static str {
    let Slot::Loaded(found) = Slot::Held(Crate("lathe"), weight) else {
        println!("  not loaded");
        return "nothing";
    };
    found.0
}

fn main() {
    println!("one name, two shapes");
    {
        println!("  -> {}", label(Slot::Loaded(Crate("nails"))));
        println!("  -> {}", label(Slot::Held(Crate("glass"), 70)));
        println!("  -> {}", label(Slot::Paired { top: Crate("tea"), bottom: Crate("tin") }));
        println!("  -> {}", label(Slot::Clear));
    }

    println!("looking through a reference");
    {
        let slot = Slot::Held(Crate("copper"), 60);
        println!("  {} {}", heavier(&slot), heavier(&Slot::Clear));
        let other = Slot::Loaded(Crate("flax"));
        println!("  {}", heavier(&other));
    }

    println!("patterns in a signature");
    {
        let n = unpack((Crate("a1"), Crate("a2")), [Crate("b1"), Crate("b2")]);
        println!("  {}", n);
    }

    println!("the rest of an array");
    {
        let first = first_of([Crate("front"), Crate("middle"), Crate("back")]);
        println!("  kept {}", first.0);
        let last = last_of([Crate("x"), Crate("y"), Crate("z")]);
        println!("  kept {}", last.0);
        let row = [Crate("p"), Crate("q"), Crate("r"), Crate("s")];
        let [head, middle @ .., tail] = row;
        println!("  {} and {} around {}", head.0, tail.0, middle.len());
        drop(head);
        println!("  the head is gone");
    }

    println!("a name for the whole and a look inside");
    {
        let slot = Some(Crate("whole"));
        match slot {
            all @ Some(Crate("whole")) => println!("  all of it: {}", all.is_some()),
            other => println!("  something else: {}", other.is_none()),
        }
        println!("  after the first");
        let pair = (Crate("left"), 7);
        let both @ (_, 1..=9) = pair else { panic!("out of range") };
        println!("  both: {} {}", (both.0).0, both.1);
    }

    println!("alternatives, nested");
    {
        let cargo: Result<Option<Crate>, Crate> = Ok(Some(Crate("silk")));
        match cargo {
            Ok(Some(found)) | Err(found) => println!("  found {}", found.0),
            Ok(None) => println!("  nothing"),
        }
        println!("  after the silk");
        let refused: Result<Option<Crate>, Crate> = Err(Crate("slate"));
        if let Ok(Some(found)) | Err(found) = refused {
            println!("  found {}", found.0);
        }
        println!("  after the slate");
        let slots = vec![
            Slot::Paired { top: Crate("t1"), bottom: Crate("b1") },
            Slot::Held(Crate("h1"), 5),
            Slot::Loaded(Crate("l1")),
            Slot::Clear,
        ];
        let mut kept = Vec::new();
        for slot in slots {
            match slot {
                Slot::Paired { top: one, bottom: _ } | Slot::Held(one, 0..=9) | Slot::Loaded(one) => {
                    kept.push(one)
                }
                _ => println!("  nothing to keep"),
            }
            println!("  -- next slot");
        }
        println!("  kept {}", kept.len());
    }

    println!("made to be taken apart");
    {
        // what is made for a pattern, and not taken by it, goes when the statement is over
        let (kept, _) = (Crate("anvil"), Crate("bellows"));
        println!("  {} kept", kept.0);
        let Slot::Held(one, _) = Slot::Held(Crate("coke"), 2) else {
            return;
        };
        let [first, ..] = [Crate("dies"), Crate("emery"), Crate("flux")];
        println!("  {} and {}", one.0, first.0);
        match (Slot::Paired { top: Crate("gauge"), bottom: Crate("hasp") }) {
            Slot::Paired { top, .. } => println!("  {} on top", top.0),
            _ => println!("  no pair"),
        }
        println!("  after the match");
        match (Crate("ingot"), Crate("jig")) {
            (_, second) => println!("  {} second", second.0),
        }
        println!("  after that one");
        if let Slot::Held(_, weight) = Slot::Held(Crate("kiln"), 4) {
            println!("  held, weighing {}", weight);
        }
        println!("  after the if");
        println!("  {}", loaded(6));
    }

    println!("one arm takes all of it, another a part");
    {
        // what the arm leaves stays in the variable, until the variable goes
        let stack = (Crate("mallet"), Crate("nail"));
        match stack {
            (upper, _) if upper.0.len() > 4 => println!("  {} off the top", upper.0),
            both => println!("  both, under {}", both.0 .0),
        }
        println!("  after the first match");
        let stack = (Crate("oar"), Crate("peg"));
        match stack {
            (upper, _) if upper.0.len() > 4 => println!("  {} off the top", upper.0),
            both => println!("  both, under {}", both.0 .0),
        }
        println!("  after the second");
        // a value made for the match goes when the match is over
        match (Crate("quoin"), Crate("rasp")) {
            (upper, _) if upper.0.len() > 4 => println!("  {} off the top", upper.0),
            both => println!("  both, under {}", both.0 .0),
        }
        println!("  after the third");
        let slot = Slot::Paired { top: Crate("sieve"), bottom: Crate("trowel") };
        if let Slot::Paired { top, .. } = slot {
            println!("  {} from the pair", top.0);
        }
        let spare = Some((Crate("urn"), 2));
        if let all @ Some(_) = spare {
            println!("  all of it: {}", all.is_some());
        }
        println!("  after the ifs");
    }

    println!("the same name again");
    {
        // what is taken out is given the name of what it is taken out of
        let hold = Some(Crate("anvil"));
        if let Some(hold) = hold {
            println!("  in the hold: {}", hold.0);
        }
        println!("  after the if");
        let slot = Slot::Held(Crate("keg"), 7);
        let weight = match slot {
            Slot::Held(slot, weight) => {
                println!("  held: {}", slot.0);
                weight
            }
            Slot::Loaded(slot) => slot.0.len() as u32,
            _ => 0,
        };
        println!("  after the match: {}", weight);
        let pair = (Crate("left"), Crate("right"));
        match pair {
            (pair, _) => println!("  the first of the pair: {}", pair.0),
        }
        println!("  after the pair");
        let stack = Slot::Paired { top: Crate("lid"), bottom: Crate("base") };
        if let Slot::Paired { top: stack, .. } = stack {
            println!("  the top of the stack: {}", stack.0);
        }
        println!("  after the stack");
        let either = Slot::Loaded(Crate("vat"));
        if let Slot::Loaded(either) | Slot::Held(either, _) = either {
            println!("  either way: {}", either.0);
        }
        println!("  after either");
        let row = [Crate("bow"), Crate("stern")];
        match row {
            [row, ..] => println!("  the head of the row: {}", row.0),
        }
        println!("  after the row");
        // a closure that owns what it took is taken out of its Option like any other
        let flask = Crate("flask");
        let pour = Some(move || {
            let held = &flask;
            held.0.len()
        });
        if let Some(pour) = pour {
            println!("  poured: {}", pour());
        }
        println!("  after the pour");
        // and a function that owns nothing is only copied out of what it was in,
        // whatever else is in there
        let weights = Crate("weights");
        let twice: fn(u32) -> u32 = doubled;
        let scale = (twice, move || {
            let held = &weights;
            held.0.len()
        });
        match scale {
            (scale, _) => println!("  on the scale: {}", scale(4)),
        }
        println!("  and after: {} {}", (scale.0)(5), (scale.1)());
    }

    println!("let else");
    {
        let slot = Slot::Held(Crate("ore"), 3);
        let Slot::Held(found, weight) = slot else {
            println!("  not held");
            return;
        };
        println!("  {} weighing {}", found.0, weight);
        let empty = Slot::Paired { top: Crate("over"), bottom: Crate("under") };
        let (Slot::Loaded(one) | Slot::Held(one, _)) = empty else {
            println!("  not a single crate");
            return;
        };
        println!("  never printed: {}", one.0);
    }
    println!("never printed either");
}
