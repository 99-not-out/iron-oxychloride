// A range that has a start and no end is over when its type has no number
// left, and says so in the turn before: the number after is worked out as one
// is handed out.

fn main() {
    println!("{:?}", (252u8..).take(3).collect::<Vec<_>>());
    let mut kept = 125i8..;
    println!("{:?} {:?} {kept:?}", kept.next(), kept.next());
    println!(
        "{:?}",
        std::panic::catch_unwind(move || kept.next()).is_err()
    );
    println!(
        "{:?}",
        std::panic::catch_unwind(|| (254u8..).take(2).count()).is_err()
    );
    let mut last = 'a';
    for (letter, code) in ('a'..='e').zip(253u8..) {
        println!("{letter} {code}");
        last = letter;
        if code == 254 {
            break;
        }
    }
    println!("{last}");
    for number in 253u8.. {
        println!("{number}");
    }
}
