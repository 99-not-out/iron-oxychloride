// Drop: a value is told when its owner is done with it, and not before.

struct Flag(&'static str);

impl Drop for Flag {
    fn drop(&mut self) {
        println!("  lowered {}", self.0);
    }
}

struct Mast {
    name: &'static str,
    top: Flag,
    yard: Flag,
}

impl Drop for Mast {
    fn drop(&mut self) {
        println!("  struck the {} mast", self.name);
    }
}

// no Drop of its own: only its fields are told
struct Pair {
    left: Flag,
    right: Flag,
}

// a struct with nothing in it is made by being named
struct Flare;

impl Drop for Flare {
    fn drop(&mut self) {
        println!("  a flare burns out");
    }
}

fn sighted(_flare: &Flare) -> &'static str {
    "sighted"
}

trait Signal {
    fn sent(self) -> usize;
}

impl Signal for Flag {
    fn sent(self) -> usize {
        println!("  sending {}", self.0);
        self.0.len()
    }
}

// both sides of a `+` are given to it
impl std::ops::Add for Flag {
    type Output = usize;

    fn add(self, other: Flag) -> usize {
        println!("  adding {} to {}", other.0, self.0);
        self.0.len() + other.0.len()
    }
}

impl Flag {
    // the method is given the flag, and the flag goes when the method is done
    fn dipped(self) -> &'static str {
        println!("  dipping {}", self.0);
        self.0
    }

    fn passed_on(self) -> Flag {
        self
    }
}

impl Pair {
    // one half is handed back; the other goes with the method
    fn left_only(self) -> Flag {
        println!("  splitting {} from {}", self.left.0, self.right.0);
        self.left
    }
}

fn rehoist(flag: &mut Flag, pair: &mut Pair, row: &mut Vec<Flag>) {
    *flag = hoist("xray");
    *pair = Pair { left: hoist("yankee"), right: hoist("zulu") };
    *row = Vec::new();
    println!("  all three are new");
}

fn hoist(name: &'static str) -> Flag {
    println!("  hoisted {}", name);
    Flag(name)
}

fn salute(flag: Flag) {
    println!("  saluted {}", flag.0);
}

fn relay(flag: Flag) -> Flag {
    flag
}

fn longer(a: Flag, b: Flag) -> Flag {
    if a.0.len() >= b.0.len() { a } else { b }
}

fn first_long(names: &[&'static str]) -> Option<Flag> {
    for name in names {
        let flag = hoist(name);
        if name.len() > 5 {
            return Some(flag);
        }
        println!("  {} is too short", name);
    }
    None
}

fn main() {
    println!("backwards from the order they were made");
    {
        let _a = hoist("alpha");
        let _b = hoist("bravo");
        let _c = hoist("charlie");
        println!("  all three fly");
    }

    println!("dropped by hand, moved, and given away");
    {
        let first = hoist("delta");
        let second = hoist("echo");
        drop(first);
        let third = hoist("foxtrot");
        std::mem::drop(third);
        println!("  foxtrot is struck by the full name of that");
        let moved = second;
        println!("  echo is now {}", moved.0);
        salute(moved);
        println!("  after the salute");
    }

    println!("passed through a function, or chosen by one");
    {
        let kept = relay(hoist("foxtrot"));
        println!("  still {}", kept.0);
        let chosen = longer(hoist("golf"), hoist("hotel"));
        println!("  chose {}", chosen.0);
    }

    println!("with no name to live under");
    {
        hoist("india");
        let _ = hoist("juliet");
        let _named = hoist("kilo");
        println!("  {} letters", hoist("lima").0.len());
        println!("  a flare is {}", sighted(&Flare));
        let _ = Flare;
        println!("  and another");
        let _kept = Flare;
        println!("  end of the block");
    }

    println!("a struct first, then its fields in order");
    {
        let _mast = Mast { name: "main", top: hoist("mike"), yard: hoist("november") };
        println!("  rigged");
    }

    println!("replaced by assignment");
    {
        let mut flying = hoist("oscar");
        println!("  about to change");
        flying = hoist("papa");
        println!("  {} flies", flying.0);
    }

    println!("replaced through a reference");
    {
        let mut flag = hoist("uniform");
        let mut pair = Pair { left: hoist("victor"), right: hoist("whiskey") };
        let mut row = vec![hoist("able"), hoist("baker")];
        rehoist(&mut flag, &mut pair, &mut row);
        println!("  {} {} {} {}", flag.0, pair.left.0, pair.right.0, row.len());
    }

    println!("a method that is given its receiver");
    {
        let name = hoist("charlie two").dipped();
        println!("  {} was dipped", name);
        let kept = hoist("dog").passed_on();
        println!("  {} was passed on", kept.0);
        let count = hoist("easy").sent();
        println!("  {} letters sent", count);
        let half = Pair { left: hoist("fox"), right: hoist("george") }.left_only();
        println!("  {} is left", half.0);
        let letters = hoist("how") + hoist("item");
        println!("  {} letters in the two", letters);
    }

    println!("hidden by another of the same name");
    {
        let flag = hoist("quebec");
        let flag = Flag(if flag.0.len() > 4 { "romeo" } else { "sierra" });
        println!("  {} flies", flag.0);
    }

    println!("held in a Vec, an Option and a tuple");
    {
        let mut locker = vec![hoist("tango"), hoist("uniform"), hoist("victor"), hoist("whiskey")];
        let spare = Some(hoist("xray"));
        let pair = (hoist("yankee"), 7);
        locker.remove(1);
        println!("  one taken out");
        let popped = locker.pop();
        println!("  popped {:?}", popped.as_ref().map(|flag| flag.0));
        locker.truncate(1);
        println!("  {} {} {}", locker.len(), spare.is_some(), pair.1);
    }

    println!("every turn of a loop");
    for name in ["zulu", "able"] {
        let _flag = hoist(name);
        println!("  flying {}", name);
    }

    println!("on the way out of a function");
    {
        let found = first_long(&["baker", "dog", "easy-going", "fox"]);
        println!("  found {:?}", found.as_ref().map(|flag| flag.0));
        let none = first_long(&["how"]);
        println!("  found {}", none.is_some());
    }

    println!("taken apart");
    {
        let pair = Pair { left: hoist("item"), right: hoist("jig") };
        let Pair { left, right } = pair;
        println!("  {} and {}", left.0, right.0);
        drop(right);
        println!("  left is left");
    }
    {
        let pair = Pair { left: hoist("king"), right: hoist("love") };
        let kept = pair.right;
        println!("  kept {}", kept.0);
    }
    {
        let both = (hoist("mike two"), hoist("nan"));
        let (_, second) = both;
        println!("  took {}", second.0);
    }

    println!("matched");
    {
        let maybe = Some(hoist("oboe"));
        match maybe {
            Some(flag) => println!("  matched {}", flag.0),
            None => println!("  nothing"),
        }
        println!("  after the match");
        let again = Some(hoist("peter"));
        if let Some(flag) = &again {
            println!("  looked at {}", flag.0);
        }
        println!("  after the look");
        if let Some(flag) = again {
            println!("  took {}", flag.0);
        }
        println!("  after the taking");
    }

    println!("out of an Option, and back in");
    {
        let mut slot = Some(hoist("queen"));
        let was = slot.take();
        println!("  slot is empty: {}", slot.is_none());
        slot = Some(hoist("roger"));
        drop(was);
        println!("  put back");
        slot = None;
        println!("  emptied: {}", slot.is_none());
        let old = std::mem::replace(&mut slot, Some(hoist("sugar")));
        println!("  replaced nothing: {}", old.is_none());
    }

    println!("boxed");
    {
        let boxed = Box::new(hoist("tare"));
        let unboxed = *boxed;
        println!("  out of the box: {}", unboxed.0);
    }

    println!("handed to a closure");
    {
        let lower = |flag: Flag| println!("  in the closure with {}", flag.0);
        lower(hoist("uncle"));
        println!("  after the call");
        let flags = vec![hoist("victor two"), hoist("william")];
        let count = flags.into_iter().map(|flag| flag.0.len()).filter(|n| *n > 7).count();
        println!("  {} long", count);
    }
    println!("done");
}
