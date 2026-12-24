// Every way out of a scope drops what the scope owned.

struct Cask(&'static str);

impl Drop for Cask {
    fn drop(&mut self) {
        println!("  {} emptied", self.0);
    }
}

fn find(names: &[&'static str], wanted: &str) -> Result<Cask, String> {
    let _watch = Cask("the watchman's");
    for name in names {
        let cask = Cask(name);
        if *name == wanted {
            return Ok(cask);
        }
        if name.is_empty() {
            return Err(String::from("a cask with no name"));
        }
    }
    Err(format!("no {}", wanted))
}

fn open(name: &'static str) -> Result<Cask, String> {
    if name.len() > 4 {
        Err(format!("{} is too long a name", name))
    } else {
        Ok(Cask(name))
    }
}

fn both(a: &'static str, b: &'static str) -> Result<(Cask, Cask), String> {
    let first = open(a)?;
    println!("  opened {}", first.0);
    let second = open(b)?;
    Ok((first, second))
}

fn sound(cask: &Cask, limit: usize) -> Option<usize> {
    if cask.0.len() > limit {
        None
    } else {
        Some(cask.0.len())
    }
}

fn soundings(limit: usize) -> Option<usize> {
    let first = sound(&Cask("small"), limit)?;
    let second = sound(&Cask("a great deal larger"), limit)? + first;
    let third = if let Some(depth) = sound(&Cask("middling"), limit / 2) {
        depth
    } else {
        return None;
    };
    Some(second + third)
}

fn longest(a: Cask, b: Cask, c: Cask) -> Cask {
    let mut best = a;
    if b.0.len() > best.0.len() {
        best = b;
    }
    if c.0.len() > best.0.len() {
        best = c;
    }
    best
}

fn main() {
    println!("returning early");
    {
        let found = find(&["ash", "oak", "elm"], "oak");
        println!("  found {:?}", found.as_ref().map(|cask| cask.0));
        let missing = find(&["fir"], "yew");
        println!("  {:?}", missing.as_ref().err());
        let nameless = find(&["", "box"], "box");
        println!("  {:?}", nameless.as_ref().err());
    }

    println!("the question mark");
    {
        match both("teak", "sal") {
            Ok((first, second)) => println!("  both: {} {}", first.0, second.0),
            Err(why) => println!("  {}", why),
        }
        match both("lime", "mahogany") {
            Ok(_) => println!("  both"),
            Err(why) => println!("  {}", why),
        }
        match both("sycamore", "pine") {
            Ok(_) => println!("  both"),
            Err(why) => println!("  {}", why),
        }
    }

    println!("assigned more than once");
    {
        let best = longest(Cask("bay"), Cask("rowan"), Cask("holly"));
        println!("  the longest is {}", best.0);
        let last;
        last = Cask("late");
        println!("  {} was given a value after it was declared", last.0);
        let maybe;
        if best.0.len() > 3 {
            maybe = Cask("perhaps");
            println!("  {}", maybe.0);
        }
    }

    println!("leaving a loop early");
    {
        let found = loop {
            let cask = Cask("tried");
            if cask.0.len() == 5 {
                break cask;
            }
        };
        println!("  found {}", found.0);
        let row = vec![Cask("p"), Cask("q"), Cask("r"), Cask("s")];
        for cask in row {
            if cask.0 == "q" {
                println!("  skipping q");
                continue;
            }
            if cask.0 == "r" {
                println!("  stopping at r");
                break;
            }
            println!("  passed {}", cask.0);
        }
        println!("  after the loop");
        'search: for deck in ["upper", "lower"] {
            let _lamp = Cask(deck);
            for n in 1..4 {
                let _hand = Cask("a hand's");
                if deck == "lower" && n == 2 {
                    println!("  found it");
                    break 'search;
                }
            }
        }
        println!("  after the search");
        let mut stack = vec![Cask("bottom"), Cask("middle"), Cask("top")];
        while let Some(cask) = stack.pop() {
            if cask.0 == "middle" {
                break;
            }
            println!("  lifted {}", cask.0);
        }
        println!("  {} left on the stack", stack.len());
    }

    println!("matching");
    {
        let cargo = Some(Cask("guarded"));
        match cargo {
            Some(cask) if cask.0.len() > 20 => println!("  long {}", cask.0),
            Some(cask) => println!("  short {}", cask.0),
            None => println!("  none"),
        }
        println!("  after the guard");
        let other = Some(Cask("whole"));
        match other {
            None => println!("  none"),
            all => println!("  all of it: {}", all.is_some()),
        }
        println!("  after the whole");
        let pair = (Cask("near"), Cask("far"));
        let (near, _) = pair;
        println!("  took {}", near.0);
        let trio = [Cask("x"), Cask("y"), Cask("z")];
        let [first, ..] = trio;
        println!("  first of three: {}", first.0);
        let nested = Some((Cask("inner"), 3));
        if let Some((cask, n)) = nested {
            println!("  {} and {}", cask.0, n);
        }
        println!("  after the nest");
        let looked = Some(Cask("looked at"));
        match &looked {
            Some(cask) => println!("  saw {}", cask.0),
            None => println!("  nothing"),
        }
        match looked {
            Some(ref cask) if cask.0.is_empty() => println!("  empty"),
            Some(ref cask) => println!("  saw {} again", cask.0),
            None => println!("  nothing"),
        }
        println!("  still here: {}", looked.is_some());
    }

    println!("blocks that are values");
    {
        let chosen = {
            let spare = Cask("spare");
            let wanted = Cask("wanted");
            println!("  choosing between {} and {}", spare.0, wanted.0);
            wanted
        };
        println!("  chose {}", chosen.0);
        let size = if chosen.0.len() > 3 {
            let temporary = Cask("temporary");
            temporary.0.len()
        } else {
            0
        };
        println!("  {}", size);
        let length = Cask("passing").0.len();
        println!("  {}", length);
        let name = { Cask("in a block") }.0;
        println!("  {}", name);
    }

    println!("out in the middle of a statement");
    println!("  {:?}", soundings(4));
    println!("  {:?}", soundings(10));
    println!("  {:?}", soundings(20));
    println!("  {:?}", soundings(40));
    let tried = loop {
        let depth = match sound(&Cask("looped"), 3) {
            Some(depth) => depth,
            None => break 0,
        };
        break depth;
    };
    println!("  {}", tried);
    println!("done");
}
