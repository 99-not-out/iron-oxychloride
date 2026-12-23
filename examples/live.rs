// live.rs -- change a Rust program while it runs.
//
// 1. C-c C-k to compile this file.
// 2. C-c C-z, and in the REPL:  (main)
// 3. While it ticks, come back here, change what `mood` returns, and
//    press C-c C-c on it. The running loop picks the new definition up
//    on its next turn: a Rust `fn` is a Lisp function, and Lisp
//    functions can be replaced at any time.

extern "Lisp" {
    #[link_name = "cl:sleep"]
    fn sleep(seconds: f64);
}

fn mood() -> &'static str {
    "fine"
}

fn main() {
    for tick in 1..=20 {
        println!("tick {:>2}: everything is {}", tick, mood());
        sleep(1.0);
    }
}
