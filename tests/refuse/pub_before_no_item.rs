// Where statements are, what says who may name an item has an item after
// it, or it is in front of none: rustc says that, and then reads the
// statement that is there. Only a bare `pub` before a name is still taken
// for an item whose first word was left out.

macro_rules! hived {
    ($reach:vis, $($comb:tt)*) => { $reach $($comb)* };
}

macro_rules! capped {
    ($reach:vis, $cell:item) => { $reach $cell };
}

fn smoke() {}

// A call, a block, a number: each is a statement after its `pub`, and the
// next `pub` is told the same.
fn inspecting() {
    pub(crate) smoke();
    pub(super) smoke();
    pub self::smoke();
    pub crate::smoke();
    pub 7;
    pub { smoke() }
    pub if true { smoke() }
    pub;
}

fn weighing() -> u8 {
    pub(crate) 7
}

fn feeding() {
    pub(in crate) smoke()
}

// A `let` is no expression: that is said as well, and the variable is
// there for what comes after.
fn marking() -> u8 {
    pub let queen = 3;
    queen
}

fn clipping() -> u8 {
    hived!(pub, let drone = 4;);
    drone
}

// What a macro matched as `pub` is a `pub` before a name, which is an item
// whose first word is missing. Matched as more than `pub`, it is in front
// of no item.
fn uniting() {
    hived!(pub, smoke(););
    hived!(pub(crate), smoke(););
}

// With nothing after it, an expression is missing: and what a macro
// matched as an item is no item after it.
fn requeening() {
    hived!(pub,);
}

fn splitting() {
    capped!(pub, fn nucleus() {});
}

fn main() {}
