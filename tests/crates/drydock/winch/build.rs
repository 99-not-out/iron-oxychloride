fn main() {
    // for the scripts of the crates that need this one
    println!("cargo:teeth=42");
    println!("cargo::metadata=rope-kind=hemp");
    println!(
        "cargo:rustc-env=WINCH_ROPE=hemp, {}",
        std::env::var("CARGO_MANIFEST_LINKS").unwrap()
    );
}
