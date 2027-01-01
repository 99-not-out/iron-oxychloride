fn main() {
    println!("cargo:rustc-link-search=native=/opt/hoist/lib");
    println!("cargo:rustc-link-lib=static=hoist");
}
