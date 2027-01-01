//! Asks what the script of `rope` said.

fn main() {
    let strands = std::env::var("DEP_ROPE_STRANDS").unwrap();
    println!("cargo::rustc-env=STRANDS={strands}");
}
