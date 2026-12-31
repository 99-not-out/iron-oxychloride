fn main() {
    println!("{:?} {:?}", sand::scoop(), sand::scoop());
    println!("{}", lead::cast());
    println!("{:?} {}", sand::scoop(), lead::cast());
    println!("{} {}", stone::WEIGHT, env!("CARGO_CRATE_NAME"));
    println!(
        "{} {} {:?} {:?}",
        env!("CARGO_PKG_VERSION_PRE"),
        env!("CARGO_PKG_LICENSE"),
        option_env!("CARGO_PKG_HOMEPAGE"),
        option_env!("CARGO_NO_SUCH_THING")
    );
}
