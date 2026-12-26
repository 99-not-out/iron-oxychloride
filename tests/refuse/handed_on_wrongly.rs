// What one macro matched and handed to another is refused where it cannot
// be read as what the other wants, or as what the place it is written in
// wants. It is one whole thing by then, so what is wrong is said of the
// `$name` that it was written for, and not of its tokens: unless they are
// what is wrong.

macro_rules! shown { ($e:expr) => { $e }; }
macro_rules! named { ($p:path) => { 0 }; }
macro_rules! stated { ($s:stmt) => { 0 }; }
macro_rules! declared { ($i:item) => { 0 }; }
macro_rules! noted { ($m:meta) => { 0 }; }
macro_rules! boxed { ($b:block) => { 0 }; }
macro_rules! exact { ($l:literal) => { 0 }; }

// No rule has a place for it.
macro_rules! a_type_shown { ($t:ty) => { shown!($t) }; }
macro_rules! a_step_shown { ($s:stmt) => { shown!($s) }; }
macro_rules! a_sum_exact { ($e:expr) => { exact!($e) }; }

// A type is no expression and no pattern, though it be a name.
macro_rules! a_type_used { ($t:ty) => { $t }; }
macro_rules! a_type_called { ($t:ty) => { $t::new() }; }
macro_rules! a_type_matched { ($t:ty) => { match 3 { $t => 1, _ => 0 } }; }

// A rule may be tried with what it cannot then read.
macro_rules! a_sum_named { ($e:expr) => { named!($e) }; }
macro_rules! a_name_declared { ($p:path) => { declared!($p) }; }
macro_rules! a_mark_boxed { ($l:lifetime) => { boxed!($l: { 1 }) }; }

// These are wrong for what was matched, and it is there that rustc points.
macro_rules! a_reach_stated { ($v:vis door) => { stated!($v 1) }; }
macro_rules! a_list_noted { ($p:path) => { noted!($p) }; }

// A token tree is the tokens that it was; but one that is written a second
// time is there for the `$name`, and that is where the second is.
macro_rules! said_twice { ($x:tt) => { shown!(1 $x 2) + shown!(3 $x) }; }

// What one `$name` writes at each turn of a repetition is written once, for
// all that: it is where it came from, each time.
macro_rules! paired { ($a:ident $b:tt) => { 0 }; }
macro_rules! each_paired { ($x:tt ; $($y:tt)*) => { [$(paired!($x $y)),*] }; }

// (So is a tree in brackets, to its last bracket: and what is wrong there
// each time is one thing wrong.)
macro_rules! each_shown { ($x:tt ; $($y:tt)*) => { [$(shown!($y + $x)),*] }; }

// But the `$name` of a macro that calls itself writes it once for each of
// the calls: and from the second on it is there for the `$name`.
macro_rules! knocked {
    (rap rap ; $x:ident) => { 0 };
    ($($rap:ident)? ; $x:tt) => { knocked!($($rap)? rap ; $x) };
}

// So does the `$name` of a macro whose call another macro wrote twice.
macro_rules! shut { ($x:tt) => { { let bolt: u8 = $x; bolt } }; }
macro_rules! both_leaves { ($($leaf:tt)*) => { [$($leaf)*, $($leaf)*] }; }

// A run of tokens that `$(...)*` or `$(...)+` writes for one `$name` alone is
// the caller's still, and nothing is written for the `$name`: so the macro
// that is handed one of them is the first to write it.
macro_rules! hinged { ($x:tt) => { { let pin: u8 = $x; pin } }; }
macro_rules! swung_wide { ($($leaf:tt)*) => { hinged!($($leaf)*) }; }
macro_rules! swung_to { ($($leaf:tt)+) => { hinged!($($leaf)+) }; }

// Not so with `?`, nor with anything between the times, or beside the `$name`.
macro_rules! left_ajar { ($($leaf:tt)?) => { hinged!($($leaf)?) }; }
macro_rules! propped { ($($leaf:tt),*) => { hinged!($($leaf),*) }; }
macro_rules! hung { ($x:tt $y:tt) => { { let pin: u8 = $x; pin } }; }
macro_rules! wedged { ($($leaf:tt $jamb:tt)*) => { hung!($($leaf $jamb)*) }; }

// What a macro wrote of its own is another token each time that the macro is
// called: each time, it is handed on for the first time.
macro_rules! latched { () => { each_paired!(7 ; p) }; }

// What was matched as an expression is one tree, and is handed on as one: the
// second time that it is written as a tree, it is where that `$name` is.
macro_rules! a_sum_passed { ($e:expr) => { passed_on!($e) }; }
macro_rules! passed_on { ($x:tt) => { passed_in!($x) }; }
macro_rules! passed_in { ($x:tt) => { exact!($x) }; }

// A word that is written as a name is where that `$name` is, whatever was
// written of it before: and from there it is handed on for the first time.
macro_rules! a_word_named { ($x:tt) => { named_on!($x) }; }
macro_rules! named_on { ($i:ident) => { passed_last!($i) }; }
macro_rules! passed_last { ($x:tt) => { exact!($x) }; }

fn main() {
    let _ = a_type_shown!(u8);
    let _ = a_step_shown!(let latch = 1);
    let _ = a_sum_exact!(1 + 2);
    let _ = a_type_used!(u8);
    let _ = a_type_called!(Vec<u8>);
    let _ = a_type_matched!(u8);
    let _ = a_sum_named!(1 + 2);
    let _ = a_name_declared!(hall::door);
    let _ = a_mark_boxed!('up);
    let _ = a_reach_stated!(pub(crate) door);
    let _ = a_list_noted!(Vec<u8>);
    let _ = said_twice!(+);
    let _ = each_paired!(7 ; p q);
    let _ = each_shown!((1 -) ; 2 3);
    let _ = knocked!(; 7);
    let _ = both_leaves!(shut!(fn));
    let _ = swung_wide!(fn);
    let _ = swung_to!(fn);
    let _ = left_ajar!(fn);
    let _ = propped!(fn);
    let _ = wedged!(fn if);
    let _ = latched!();
    let _ = latched!();
    let _ = a_sum_passed!(1 + 2);
    let _ = a_word_named!(knocker);
    let _ = shown!('up: 1);
    let _ = shown!('static: loop {});
    let _ = stated!(pub 1);
}
