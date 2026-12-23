#[derive(Debug)]
enum State {
    Ready,
    Broken(String),
}

fn check(s: &State) -> u32 {
    match s {
        State::Ready => 1,
        State::Broken(why) => panic!("the machine is broken: {} ({:?})", why, s),
    }
}

fn main() {
    println!("{}", check(&State::Ready));
    println!("{}", check(&State::Broken("out of coffee".to_string())));
}
