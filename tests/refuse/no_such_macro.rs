// Macros that there are none of, where they are called.

mod yard {
    macro_rules! careen {
        () => {
            "hauled out"
        };
    }

    pub fn dry() -> &'static str {
        careen!()
    }
}

fn never_defined() -> i32 {
    haul_in!(3)
}

// A macro is there from its definition on, not before.
fn too_soon() -> i32 {
    weigh_anchor!()
}

macro_rules! weigh_anchor {
    () => {
        7
    };
}

// A module's macros stay in it.
fn left_in_the_yard() -> &'static str {
    careen!()
}

// Only a macro that is exported is the crate's.
fn not_exported() -> i32 {
    crate::weigh_anchor!()
}

// The places that are not for expressions.
struct Hold {
    tons: stowed!(u32),
}

fn sounded(fathoms: i32) -> i32 {
    match fathoms {
        shoal!() => 1,
        _ => 0,
    }
}

impl Hold {
    ballast!();
}

trait Pilot {
    soundings!();
}

lading!();

fn made_fast() {
    belay!();
}

// A block's macros end with the block,
fn after_the_block() -> i32 {
    {
        macro_rules! lead_line {
            () => {
                9
            };
        }
    }
    lead_line!()
}

// and a function's with the function.
fn kedging() -> i32 {
    macro_rules! kedge {
        () => {
            1
        };
    }
    kedge!()
}

fn no_kedge() -> i32 {
    kedge!()
}

// What else means nothing is said along with these.
fn adrift() -> i32 {
    mooring
}

fn main() {
    println!("{} {} {}", never_defined(), too_soon(), left_in_the_yard());
    println!("{} {} {}", not_exported(), sounded(2), after_the_block());
    println!("{} {} {} {}", kedging(), no_kedge(), adrift(), yard::dry());
    made_fast();
}
