// What one macro matched as a token tree and handed to another, which wrote
// it again, is from then on where the `$name` is that the second one wrote it
// for: all that is wrong with it is said there. It is the caller's token for
// all that, and no macro's: so nothing is said of a call, and what is wrong
// in two calls is one thing wrong.

macro_rules! weighed {
    ($parcel:tt) => {{
        let ounces: u32 = $parcel;
        ounces
    }};
}

macro_rules! posted {
    ($parcel:tt) => {
        weighed!($parcel)
    };
}

// It cannot be read where it is written.
fn counter() -> u32 {
    posted!(fn)
}

fn other_counter() -> u32 {
    posted!(fn)
}

// Nor can what is in its brackets, to the end: and a bracket is where the
// tree is.
fn scales() -> u32 {
    posted!((3 +))
}

// It is a name that nothing is known by.
fn sorting_office() -> u32 {
    posted!(no_such_scales)
}

// And a third macro hands it to the second: it is where the last wrote it.
macro_rules! forwarded {
    ($parcel:tt) => {
        posted!($parcel)
    };
}

fn redirected() -> u32 {
    forwarded!(struct)
}

// A token that a macro wrote is that macro's, and so the call of that macro
// is said: of each call.
macro_rules! franked {
    () => {
        posted!(no_such_stamp)
    };
}

fn hatch() -> u32 {
    franked!()
}

fn other_hatch() -> u32 {
    franked!()
}

macro_rules! returned {
    () => {
        posted!(fn)
    };
}

fn dead_letters() -> u32 {
    returned!()
}

// A word that was matched as a name is that name's `$name`, and is handed on
// from there: the call that is said is the one that the name was matched for.
macro_rules! pigeonholed {
    ($slot:tt) => {
        if true $slot
    };
}

macro_rules! sorted {
    ($slot:tt) => {
        pigeonholed!($slot)
    };
}

macro_rules! addressed {
    ($town:ident) => {
        sorted!($town)
    };
}

fn round() {
    addressed!(harbour);
}

// A token that was handed on so, and is then matched as a name: what cannot
// be read is said of the name's `$name`, as it is of any name that a macro
// matched; but the name itself is where the token was by then.
macro_rules! labelled {
    ($tag:ident) => {
        if true $tag
    };
}

macro_rules! bagged {
    ($sack:tt) => {
        labelled!($sack)
    };
}

macro_rules! collected {
    ($sack:tt) => {
        bagged!($sack)
    };
}

fn van() {
    collected!(mailbag);
}

macro_rules! sealed {
    ($tag:ident) => {{
        let wax: u32 = $tag;
        wax
    }};
}

macro_rules! sacked {
    ($sack:tt) => {
        sealed!($sack)
    };
}

macro_rules! emptied {
    ($sack:tt) => {
        sacked!($sack)
    };
}

fn depot() -> u32 {
    emptied!(no_such_sack)
}

// And a name that was matched as one first is where it was written, however
// it is handed on after that.
macro_rules! registered {
    ($town:ident) => {
        posted!($town)
    };
}

fn ledger() -> u32 {
    registered!(no_such_town)
}

fn main() {
    println!("{}", counter() + sorting_office() + hatch());
}
