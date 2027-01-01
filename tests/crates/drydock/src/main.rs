use drydock::{found, DEPTHS, SIGN};

fn main() {
    for (place, depth) in DEPTHS {
        println!("{place:<8}{depth:>3}");
    }
    print!("{SIGN}");
    println!("{:?}", found::said());
    for (i, part) in drydock::told().split('|').enumerate() {
        println!("{i} {part}");
    }
    // (a program of the package has the script's words as well)
    println!(
        "{} {:?}",
        env!("DRYDOCK_ASKED"),
        option_env!("DRYDOCK_NEVER")
    );
    println!("{}", if cfg!(modern) { "modern" } else { "old" });
    println!("{} {}", winch::turns(84), winch::MADE_OF);
}
