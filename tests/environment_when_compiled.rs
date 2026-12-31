// `env!` and `option_env!`: the environment that the program was compiled in.
const HOME: &str = env!("HOME");
const BERTH: Option<&str> = option_env!("CLRUST_NO_SUCH_BERTH");

macro_rules! from_outside {
    ($name:literal) => {
        option_env!($name)
    };
    ($name:literal or $else:expr) => {
        match option_env!($name) {
            Some(set) => set,
            None => $else,
        }
    };
}

fn main() {
    println!("{}", HOME == std::env::var("HOME").unwrap());
    println!("{:?} {}", BERTH, option_env!("HOME").is_some());
    let unset = option_env!("CLRUST_NO_SUCH_BERTH");
    println!("{}", unset.map_or(0, |s| s.len()));
    println!("{}", from_outside!("CLRUST_NO_SUCH_BERTH" or "adrift"));
    println!("{:?}", from_outside!("CLRUST_NO_SUCH_BERTH"));
    println!("{}", concat!("<", env!("HOME"), ">").len() - HOME.len());
    println!("{}", env!(concat!("HO", "ME"), "there is no home") == HOME);
}
