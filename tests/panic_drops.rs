// A panic leaves by way of every scope on the stack, and each drops what it owns.

struct Signal(&'static str);

impl Drop for Signal {
    fn drop(&mut self) {
        println!("  {} hauled down", self.0);
    }
}

fn sound(depth: u32) -> u32 {
    let _signal = Signal("the lead line's");
    if depth > 2 {
        panic!("no bottom at {} fathoms", depth * 10);
    }
    sound(depth + 1) + 1
}

fn main() {
    let _first = Signal("the ensign");
    {
        let _scoped = Signal("the pilot flag");
        println!("  the pilot flag is flying");
    }
    let held = vec![Signal("the first pennant"), Signal("the second pennant")];
    println!("  {} pennants", held.len());
    let n = sound(0);
    println!("  never printed: {}", n);
}
