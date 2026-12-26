// A word that a macro matched as `$name:ident` is called an identifier where
// rustc says what it has found, and what was matched as `$name:lifetime` is
// called a lifetime. A word that the program wrote, or that was matched as a
// token tree, is called nothing; and a keyword is a keyword however it came.

macro_rules! wound { (7) => { 0 }; }

macro_rules! by_name { ($wheel:ident) => { wound!($wheel) }; }
macro_rules! by_beat { ($beat:lifetime) => { wound!($beat) }; }
macro_rules! by_tree { ($wheel:tt) => { wound!($wheel) }; }
macro_rules! by_two_trees { ($wheel:tt) => { by_tree!($wheel) }; }

// What is left over, when the macro has written an expression.
macro_rules! struck { ($wheel:ident) => { 12 $wheel }; }
macro_rules! chimed { ($beat:lifetime) => { 12 $beat }; }

// And where one thing only can stand.
macro_rules! regulated { ($wheel:ident) => { if true $wheel }; }

fn main() {
    let _ = by_name!(escapement);
    let _ = by_name!(r#loop);
    let _ = by_name!(loop);
    let _ = by_beat!('tick);
    let _ = by_tree!(escapement);
    let _ = by_tree!('tick);
    let _ = by_two_trees!(escapement);
    let _ = by_two_trees!('tick);
    let _ = struck!(pendulum);
    let _ = chimed!('tock);
    regulated!(pallet);
}
