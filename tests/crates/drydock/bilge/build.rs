fn main() {
    // (every program of a Unix is linked with this one; clrust links nothing)
    println!("cargo:rustc-link-lib=c");
}
