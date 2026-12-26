// The call of a macro takes no `pub`, and neither does the definition of
// one: rustc says so and goes on as if the `pub` were not there. What the
// call writes is read all the same, and what is wrong in it is found.

macro_rules! set {
    ($($sort:tt)*) => { $($sort)* };
}

macro_rules! locked {
    ($reach:vis, $($sort:tt)*) => { $reach $($sort)* };
}

// (What `struck` writes first is a token that `restruck` handed to it.)
macro_rules! struck {
    ($sort:tt $($more:tt)*) => { $sort $($more)* };
}

macro_rules! restruck {
    ($sort:tt $($more:tt)*) => { struck!($sort $($more)*); };
}

#[macro_export]
macro_rules! proofed {
    () => { let _slip: u8 = no_such_slip; };
}

// Among the items of a module. Whatever the `pub` reaches to, it is `pub`
// that the call is said to take none of: but a definition is told of all
// that was written.
mod forme {
    pub set!(fn quoin() -> u8 { no_such_quoin });
    pub(crate) set!(fn chase() -> u8 { no_such_chase });
    pub(in crate::forme) set!(fn furniture() -> u8 { no_such_furniture });
    pub set! { fn sidestick() -> u8 { no_such_sidestick } }
    locked!(pub, set!(fn footstick() -> u8 { no_such_footstick }););
    locked!(pub(crate), set!(fn reglet() -> u8 { no_such_reglet }););

    pub macro_rules! inked { () => { no_such_ink }; }
    pub(crate) macro_rules! damped { () => { no_such_damp }; }
    locked!(pub(super), macro_rules! dried { () => { no_such_rack }; });
    fn pulled() -> u8 { inked!() }
    fn pressed() -> u8 { damped!() }
    fn hung() -> u8 { dried!() }

    // A `pub` that one macro handed to another is where the other's
    // `$name` is, for this as for anything.
    restruck!(pub set!(fn shooting_stick() -> u8 { no_such_mallet }););
    restruck!(pub macro_rules! planed { () => { no_such_planer }; });
    fn levelled() -> u8 { planed!() }
}

struct Platen;

// Among what an `impl` holds, a type's own or a trait's.
impl Platen {
    pub set!(fn tympan(&self) -> u8 { no_such_tympan });
    pub(crate) set!(fn frisket(&self) -> u8 { no_such_frisket });
    pub set! { fn bar(&self) -> u8 { no_such_bar } }
    locked!(pub, set!(fn coffin(&self) -> u8 { no_such_coffin }););
}

trait Pressman {
    fn pull(&self) -> u8;
    pub set!(fn beat(&self) -> u8 { no_such_ball });
}

trait Devil {
    pub(crate) set!(fn hang(&self) -> u8 { no_such_line });
}

// (The call is made here too: `pull` is there, or the impl would lack it.)
impl Pressman for Platen {
    pub set!(fn pull(&self) -> u8 { 3 });
}

impl Devil for Platen {}

// What a trait holds is as public as the trait, and so is what the impl of
// one holds: a `pub` there is refused for itself.
trait Compositor {
    pub fn justify(&self);
    pub(crate) fn lead(&self) {}
    pub const MEASURE: u8;
    pub type Stick;
    locked!(pub, fn distribute(&self););
}

impl Compositor for Platen {
    pub fn justify(&self) {}
    pub const MEASURE: u8 = 24;
    pub(crate) type Stick = u8;
    locked!(pub, fn distribute(&self) {});
}

// Nor is an `impl` anybody's to name.
pub impl Platen {
    fn rounce(&self) {}
}

trait Flyboy {}

// (And a `pub` with no member after it is refused as that, and no more.)
pub(crate) impl Flyboy for Platen {
    locked!(pub,);
}

// Where statements are, a `pub` stands in front of no item, and that is
// what is said of it: the call is made as the statement it is.
fn imposed() {
    pub set!(let sheet = no_such_sheet;);
}

fn backed() -> u8 {
    pub(crate) set!(fn perfected() -> u8 { no_such_register });
    7
}

fn folded() -> u8 {
    pub set!(7)
}

fn gathered() {
    locked!(pub(crate), set!(let quire = no_such_quire;););
}

fn sewn() {
    pub macro_rules! glued { () => { no_such_glue }; }
    let _spine: u8 = glued!();
}

fn rounded() {
    restruck!(pub set!(let _joint = no_such_backing;););
}

// (A macro that is called by the crate's path, or by the library's, is
// called for all that.)
fn read_over() {
    pub crate::proofed!();
}

fn collated() {
    pub(crate) std::println!("{}", no_such_signature);
}

// In an `impl` and in a trait no macro is defined, with a `pub` or without.
impl Platen {
    set!(pub macro_rules! cased { () => {}; });
}

trait Binder {
    set!(pub(crate) macro_rules! trimmed { () => {}; });
}

fn main() {}
