// Where a value that no variable was given is dropped: at the end of its
// statement, or sooner, or (for one that a `let` keeps) at the end of the block.

struct Noisy(&'static str);

impl Drop for Noisy {
    fn drop(&mut self) {
        println!("    drop {}", self.0);
    }
}

struct Pair<'a> {
    left: &'a Noisy,
    right: &'a Noisy,
}

fn make(name: &'static str) -> Noisy {
    println!("    make {}", name);
    Noisy(name)
}

fn long(n: &Noisy) -> bool {
    n.0.len() > 3
}

fn size(n: &Noisy) -> usize {
    n.0.len()
}

fn perhaps(n: &Noisy) -> Option<usize> {
    if n.0.len() > 3 { Some(n.0.len()) } else { None }
}

fn note(n: &Noisy) {
    println!("    note {}", n.0);
}

fn tail_of_a_function() -> usize {
    let _local = make("local");
    size(&make("in the last line"))
}

fn lone_if(flag: bool) {
    let _local = make("local beside an if");
    if flag {
        note(&make("in the body of an if"))
    }
}

fn else_of_an_if_let(found: Option<usize>) {
    let _local = make("local beside an if let");
    if let Some(n) = found {
        println!("    found {}", n);
        note(&make("in the body of an if let"))
    } else {
        note(&make("in the else of an if let"))
    }
}

fn early(flag: bool) -> usize {
    let kept = &make("kept until the return");
    if flag {
        return size(kept) + size(&make("made for the return"));
    }
    size(kept)
}

fn main() {
    println!("conditions");
    if long(&make("if condition")) {
        println!("  then");
    }
    let mut turns = 0;
    while long(&make("while condition")) && turns < 2 {
        turns += 1;
        println!("  turn {}", turns);
    }
    println!("scrutinees");
    match long(&make("match")) {
        true => println!("  arm"),
        false => println!("  other arm"),
    }
    if let Some(n) = perhaps(&make("if let")) {
        println!("  body {}", n);
    }
    let mut left = 2;
    while let Some(n) = perhaps(&make(if left > 0 { "while let" } else { "end" })) {
        left -= 1;
        println!("  body {} {}", n, left);
    }
    let mut stack = vec![make("pushed first"), make("pushed last")];
    while let Some(top) = stack.pop() {
        println!("  popped {}", top.0);
        note(&make("in the body of a while let"))
    }
    println!("lets");
    {
        let first = make("first");
        let size_of_it = size(&make("on the way"));
        println!("  after the let {}", size_of_it);
        let kept = &make("kept");
        let last = make("last");
        println!("  end of block {} {} {}", first.0, kept.0, last.0);
    }
    {
        let pair = (&make("one"), &make("two"));
        let both = Pair { left: &make("three"), right: &make("four") };
        println!("  end of block {} {} {} {}", (pair.0).0, (pair.1).0, both.left.0, both.right.0);
    }
    {
        let chosen = if turns > 1 { &make("yes") } else { &make("no") };
        let through = {
            let _inner = make("inner");
            &make("out of the block")
        };
        let arm = match turns {
            2 => &make("two turns"),
            _ => &make("some turns"),
        };
        println!("  end of block {} {} {}", chosen.0, through.0, arm.0);
    }
    {
        let other = if turns > 5 { &make("many") } else { &make("few") };
        let found = if let Some(_n) = perhaps(&make("no")) { &make("some") } else { &make("none") };
        println!("  end of block {} {}", other.0, found.0);
    }
    {
        let (a, b) = (size(&make("taken apart")), 2);
        println!("  after the pattern {} {}", a, b);
        let _ = &make("given to nothing");
        let _ = make("given to nothing, not lent");
        println!("  end of block");
    }
    println!("bodies");
    for round in 0..2 {
        println!("  round {}", round);
        note(&make("loop body"))
    }
    let n = match turns {
        2 => size(&make("arm")),
        _ => 0,
    };
    println!("  after the match {}", n);
    let m = if turns == 2 { size(&make("then")) } else { size(&make("else")) };
    println!("  after the if {}", m);
    let both = long(&make("left of and")) && long(&make("right of and"));
    println!("  after the and {}", both);
    let either = long(&make("or")) || long(&make("right of or"));
    println!("  after the or {}", either);
    let block = { size(&make("last line of a block")) };
    println!("  after the block {}", block);
    println!("functions");
    println!("  {}", tail_of_a_function());
    lone_if(true);
    else_of_an_if_let(Some(3));
    else_of_an_if_let(None);
    println!("  {}", early(true));
    println!("  {}", early(false));
    println!("arguments");
    println!("  {} {}", size(&make("first argument")), size(&make("second argument")));
    let total = size(&make("a")) + size(&make("b")) + { size(&make("c")) };
    println!("  after the sum {}", total);
}
