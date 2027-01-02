// A `cfg_select!` of which no arm holds.
fn main() {
    let n = cfg_select! {
        windows => 1,
        target_os = "none" => 2,
    };
    println!("{n}");
}
