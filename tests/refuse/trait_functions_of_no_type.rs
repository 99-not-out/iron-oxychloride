// A function of a trait by the trait's path, and nothing to say which type it
// is the function of; or something that says a type without the trait.

trait Made {
    fn made() -> Self;
    fn count() -> u32;
}

impl Made for u8 {
    fn made() -> u8 {
        1
    }
    fn count() -> u32 {
        1
    }
}

fn takes(_text: String) {}

fn not_said() {
    let _made = Made::made();
}

fn says_nothing() -> u32 {
    Made::count()
}

fn said_too_late() {
    let made = Made::made();
    takes(made);
}

fn main() {
    not_said();
    says_nothing();
    said_too_late();
}
