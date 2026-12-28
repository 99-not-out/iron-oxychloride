// What `compile_error!` is given is read as an expression is, so a macro may write its words:
// `concat!`, `stringify!`, or a macro of the program's. They have to come to one string, and
// only one thing may be given.

macro_rules! thread_of {
    (warp) => {
        "the warp is slack"
    };
    (weft) => {
        "the weft has run out"
    };
}

macro_rules! both {
    ($first:literal, $second:literal) => {
        concat!($first, " and then ", $second)
    };
}

compile_error!(concat!("the loom is not ", "threaded"));

fn joined() {
    compile_error!(concat!("shed ", 12, ' ', true, " at ", 2.5, -3));
}

fn said_again() {
    compile_error!(stringify!(picks  <  ends));
}

fn by_a_macro_of_the_program() {
    compile_error!(thread_of!(weft));
}

fn by_two_macros() {
    compile_error!(both!("the heddles", "the reed"));
}

fn one_in_another() {
    compile_error!(concat!("no ", concat!("shuttle", " is"), " wound"));
}

fn as_a_value() -> u32 {
    let sett = compile_error!(concat!("no ", "sett"));
    sett
}

fn with_braces() {
    compile_error! { concat!("in ", "braces") }
}

fn with_a_comma_after() {
    compile_error!(concat!("one ", "comma"),);
}

fn of_no_words() {
    compile_error!(concat!());
}

fn nothing() {
    compile_error!();
}

fn two() {
    compile_error!("the first", "the second");
}

fn a_number() {
    compile_error!(42);
}

fn bytes() {
    compile_error!(b"not text");
}

fn a_line() {
    compile_error!(line!());
}

fn in_brackets() {
    compile_error!(("of its own"));
}

fn main() {}
