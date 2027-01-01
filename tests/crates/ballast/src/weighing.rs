// (the 2024 edition has these two without a `use`)
fn weighed(stones: u32) -> impl Future<Output = u32> {
    async move { stones * 14 }
}

fn in_turn<F: IntoFuture<Output = u32>>(what: F) -> u32 {
    let mut what = std::pin::pin!(what.into_future());
    let mut cx = std::task::Context::from_waker(std::task::Waker::noop());
    loop {
        if let std::task::Poll::Ready(weight) = what.as_mut().poll(&mut cx) {
            return weight;
        }
    }
}

fn main() {
    println!("{}", in_turn(weighed(2)));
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
