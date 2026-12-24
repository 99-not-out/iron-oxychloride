// A name with an `=` in it cannot be the name of an environment variable.
use std::env;

fn main() {
    env::set_var("CLRUST_TEST_OK", "fine");
    println!("{:?}", env::var("CLRUST_TEST_OK"));
    env::set_var("CLRUST=TEST", "never \"set\"");
    println!("not reached");
}
