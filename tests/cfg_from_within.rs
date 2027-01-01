// A module may say of itself, in its first lines, that it is left out: that is
// the whole module, its name with it.

#[path = "files/pier/crane.rs"]
mod crane;
#[path = "files/pier/drydock.rs"]
mod drydock;

mod winch {
    #![cfg(feature = "winch")]
    use nowhere_at_all::Rope;
    pub fn wind(rope: Rope) {
        rope.wind();
    }
}

mod bollard {
    #![cfg(not(feature = "winch"))]
    pub fn hold() -> &'static str {
        "held"
    }
}

// (so the names are free)
fn drydock() -> u32 {
    3
}

mod winch {
    pub fn wind() -> &'static str {
        "by hand"
    }
}

// A condition may be what a macro has matched.
macro_rules! where_all {
    ($(#[cfg($asked:meta)])* => $item:item) => { #[cfg(all($($asked),*))] $item };
}
macro_rules! where_any {
    ($($asked:meta),* => $item:item) => { #[cfg(any($($asked,)*))] $item };
}

where_all! { #[cfg(not(feature = "winch"))] #[cfg(not(feature = "jib"))] => fn hoist() -> u32 { 1 } }
where_all! { #[cfg(not(feature = "winch"))] #[cfg(feature = "jib")] => fn hoist() -> u32 { 2 } }
where_any! { feature = "jib", not(feature = "winch") => fn lower() -> u32 { 3 } }
where_any! { feature = "jib", feature = "winch" => fn lower() -> u32 { 4 } }

fn main() {
    println!("{} {}", hoist(), lower());
    println!("{}", crane::lift(4));
    println!("{} {} {}", bollard::hold(), winch::wind(), drydock());
}
