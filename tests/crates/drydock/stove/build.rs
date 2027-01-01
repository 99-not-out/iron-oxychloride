fn main() {
    println!("cargo:warning=nothing will come of this");
    let coal: Option<u8> = None;
    coal.expect("a stove needs coal");
}
