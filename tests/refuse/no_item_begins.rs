// A word that begins no item, where an item is to stand. If `<`, `(` or `{`
// comes after it, rustc takes it for the name of an item whose first word was
// left out, and says which word, of the name. If anything else does, the
// word can only begin the path of a macro that is called there, and rustc
// says what it wanted after the path. Each is written here by a macro, a
// call to a mistake: what one call writes is read whatever another wrote.
// (They stand in a module, where a call can only be of items.)

macro_rules! blown {
    ($($glass:tt)*) => { $($glass)* };
}

mod glasshouse {
    // After types in angle brackets, or without them: a function, by its
    // parentheses and its body; a method, by its `self`.
    blown!(gather<u8> pontil;);
    blown!(gather<u8>() {});
    blown!(gather<Vec<u8>>() {});
    blown!(gather<fn() -> u8>() {});
    blown!(gather<(pontil > marver)>() {});
    blown!(gather() {});
    blown!(gather() -> u8 { 1 });
    blown!(gather() -> u8;);
    blown!(gather(&self) {});
    blown!(gather(&'a mut self, turns: u8) {});
    blown!(gather(mut self) {});
    blown!(gather(self: Box<Self>) {});
    blown!(gather(turns: u8, self) {});
    blown!(gather(););
    blown!(gather() where u8: Copy {});
    blown!(r#gather() {});
    blown!(const gather() {});

    // A struct, by a field's colon; an enum, by anything else in the braces.
    blown!(gather<u8> { lehr: u8 });
    blown!(gather<u8> {});
    blown!(gather {});
    blown!(gather { lehr: u8 });
    blown!(gather { pub lehr: u8 });
    blown!(gather { hot cold: u8 });
    blown!(gather { hot cold cool: u8 });
    blown!(gather { pub(crate) lehr: u8 });
    blown!(gather { Clear, Flint });
    blown!(gather { cullet::batch });
    blown!(gather { : lehr });

    // With `pub` before the word it is said of the `pub`: but not with
    // `pub(crate)`.
    blown!(pub gather(););
    blown!(pub gather<T>(););
    blown!(pub gather() pontil);
    blown!(pub gather { lehr: u8 });
    blown!(pub gather {});
    blown!(pub(crate) gather() {});

    // The path of a macro: a name after each `::`, and then the `!`.
    blown!(gather::<u8> pontil;);
    blown!(gather::7;);
    blown!(gather::;);
    blown!(gather::pontil marver;);
    blown!(gather::pontil() {});
    blown!(gather::pontil<u8> marver;);
    blown!(gather::pontil {});
    blown!(gather pontil;);
    blown!(gather = 7;);
    blown!(pub(crate) gather pontil;);
    blown!(::gather pontil;);
    blown!(::gather() {});
    blown!(crate::gather pontil;);
    blown!(gather::pontil! marver;);

    // `macro_rules` without its `!` is taken for the definition that it
    // was to be.
    blown!(macro_rules pawl { () => { 1 }; });

    // Where what a macro wrote ends too soon, rustc says what it wanted
    // in other words, and just after the last of it: but not if what it
    // wanted was a name.
    blown!(gather);
    blown!(gather::);
    blown!(gather::pontil!);
    blown!(fn kindle() {} gather);

    // What a macro is given as an item is read in the same way.
    macro_rules! annealed {
        ($piece:item) => { $piece };
    }

    annealed!(gather<u8> pontil;);
    annealed!(gather() {});
    annealed!(gather { Clear, Flint });
    annealed!(gather::<u8> pontil;);
    annealed!(gather pontil;);
    annealed!(macro_rules ratchet { () => { 1 }; });
    annealed!(gather);
    annealed!(gather::);
    annealed!(gather::pontil!);
}

// A `pub` that a macro matched as a `vis` is not the word `pub`: what is
// said after it is said of the name, and a `;` after the parentheses makes
// no struct of it. Before a path that goes on with `::` a `pub` changes
// nothing, matched or written. A `vis` that matched nothing is not there
// at all: and what a macro writes may be nothing.
macro_rules! glazed {
    ($reach:vis, $($pane:tt)*) => { $reach $($pane)* };
}

macro_rules! cased {
    ($reach:vis, $piece:item) => { $reach $piece };
}

macro_rules! leaded {
    ($reach:vis, $($pane:tt)*) => { glazed!($reach, $($pane)*); };
}

mod glazier {
    glazed!(pub, gather(););
    glazed!(pub, gather {});
    glazed!(pub, gather(&self) {});
    glazed!(pub, ::gather pontil;);
    blown!(pub gather::pontil marver;);
    blown!(pub ::gather pontil;);
    glazed!(, gather(););
    glazed!(, 7);
    glazed!(,);

    // A `vis` that did match, with nothing after it, is followed by no
    // item: which is said where it was written, whoever handed it on.
    glazed!(pub,);
    leaded!(pub(crate),);

    // The call of a macro takes no `pub`: that is said, and the call is
    // made all the same.
    blown!(pub blown!(fn kindle() -> u8 { no_such_kiln }););

    // After a `vis`, though it matched nothing, what a macro matched as an
    // item is no item: it is left unread.
    cased!(, fn crate_up() {});
}

// And so is what an `impl` or a trait holds.
struct Furnace;

impl Furnace {
    blown!(gather() {});
    blown!(gather(&self) {});
    blown!(gather {});
    blown!(gather pontil;);
    blown!(lehr::gather 7;);
    blown!(const gather() {});
    blown!(gather);

    // What is not so much as a word begins nothing: it is left unread,
    // with all that follows it.
    blown!(7);
    blown!(fn kindle() {} 7);
    blown!(let lehr = 1;);
    glazed!(pub, gather(););
    glazed!(, 7);
    glazed!(,);
    cased!(, fn crate_up(&self) {});
    glazed!(pub(crate),);
}

trait Glassblower {
    blown!(gather(););
    blown!(gather<u8>(&self););
    blown!(gather 7;);
    blown!(gather::;);
    blown!(const gather(&self););
    blown!(gather);
    blown!(7);
    glazed!(, 7);
    glazed!(,);
    leaded!(pub,);
}

// A path that a macro matched is the path of a macro as well, where an
// item was to begin: and all of it, so that only the `!` can come next.
macro_rules! drawn {
    ($cane:path) => { $cane };
}

macro_rules! drawn_out {
    ($cane:path, $($more:tt)*) => { $cane $($more)* };
}

macro_rules! cased_cane {
    ($reach:vis, $cane:path) => { $reach $cane };
}

macro_rules! twisted {
    ($cane:path) => { $cane $cane };
}

// (Where it is all that a macro is given as an item, the `!` is missing
// at the end of what the macro is given.)
macro_rules! racked {
    ($piece:item) => { $piece };
}

macro_rules! pulled {
    ($reach:vis, $cane:path) => { racked!($reach $cane); };
}

// (And a path that one macro hands to another is the last thing written
// where the other's `$name` stands.)
macro_rules! stretched {
    ($rod:path) => { $rod };
}

macro_rules! reheated {
    ($cane:path) => { stretched!($cane); };
}

mod caneworker {
    drawn!(gather::pontil);
    drawn_out!(gather::pontil, 7);
    drawn_out!(gather, ::<u8>);
    drawn_out!(gather, ;);
    cased_cane!(pub, gather);
    twisted!(gather);
    pulled!(, gather::pontil);
    pulled!(pub, gather);
    reheated!(gather::pontil);

    // The name of a macro is written with no types: that is said of them,
    // and then what is said of any path.
    drawn_out!(gather::<u8>, 7);
    drawn_out!(gather<u8>::pontil, ;);
}

impl Furnace {
    drawn!(gather);
    drawn_out!(gather::pontil, marver!(););
    cased_cane!(pub(crate), gather::pontil);
}

trait Lampworker {
    drawn!(gather::pontil);
    drawn_out!(gather, 7);
    twisted!(gather::pontil);
}

// Where statements are, a `vis` that matched nothing has an item after it
// or an expression: so a `let` is none there, nor is what a macro matched
// as an item, and nothing at all is an expression that is missing.
fn annealing() -> u8 {
    glazed!(, let lehr = 1;);
    lehr
}

fn cooling() {
    glazed!(,);
}

fn crating() {
    cased!(, fn pack() {});
}

fn main() {}
