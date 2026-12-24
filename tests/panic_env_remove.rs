// Nor can the empty name, to set or to take away.
use std::env;

fn main() {
    env::remove_var("CLRUST_TEST_NEVER_SET");
    println!("nothing to remove is no failure");
    env::remove_var("");
    println!("not reached");
}
