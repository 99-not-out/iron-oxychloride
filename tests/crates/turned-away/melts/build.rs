fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    eprintln!("no coal");
    std::process::exit(3);
}
