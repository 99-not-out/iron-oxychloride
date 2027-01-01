fn main() {
    if std::env::var_os("CARGO_FEATURE_ASKS").is_some() {
        println!("cargo:rustc-cfg=may_ask");
    }
    println!("cargo:rustc-check-cfg=cfg(may_ask)");
}
