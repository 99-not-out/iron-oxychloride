// std::env::args(): the program's name, then what was on its command line.
// tests/args.args has the arguments this is run with, one to a line.
use std::env;

fn main() {
    let mut words = env::args();
    let program = words.next().expect("a program has a name");
    println!("{}", program.is_empty());

    let given: Vec<String> = words.collect();
    println!("{} after the program's name", given.len());
    for (i, arg) in given.iter().enumerate() {
        println!("{}: [{}]", i + 1, arg);
    }

    match given.first().map(|s| s.as_str()) {
        Some("raise") => {
            let by: i32 = given[1].parse().expect("a number");
            println!("raised to {}", 10 + by);
        }
        Some(other) => println!("unknown command {}", other),
        None => println!("no command"),
    }

    println!("{:?} {:?}", std::env::args().nth(3), env::args().nth(40));
    println!("{}", env::args().count());

    // a thread that the program starts is given the same
    let last = std::thread::spawn(|| env::args().last()).join().unwrap();
    println!("{:?}", last);
}
