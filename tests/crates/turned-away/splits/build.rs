fn main() {
    let width: u8 = "three";
    println!("cargo:rustc-cfg=wide=\"{width}\"");
}
