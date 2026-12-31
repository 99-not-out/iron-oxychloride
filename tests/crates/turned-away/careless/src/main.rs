// To change the environment is `unsafe` from edition 2024 on: another thread
// may be reading it. In the editions before, it is a call like any other.
use std::env;

fn main() {
    env::set_var("LANTERN", "lit");
    println!("{:?}", env::var("LANTERN"));
    unsafe { env::set_var("LANTERN", "out") };
}
