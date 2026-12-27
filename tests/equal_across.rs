// A Vec, an array and a slice are equal to one another where what they hold is: a Vec<String>
// to a Vec<&str>, and so on down. And a String has an `eq` for a str however it is borrowed.

#[derive(Debug, PartialEq, Clone)]
struct Berth { names: Vec<String>, decks: Vec<Vec<String>> }

fn crew() -> Vec<String> { vec![String::from("mate"), String::from("cook")] }

fn main() {
    let made: Vec<String> = vec![String::from("ebb"), String::from("flow")];
    let wanted = vec!["ebb", "flow"];
    println!("{} {}", made == wanted, wanted == made);
    println!("{} {}", made != wanted, made == vec!["ebb"]);
    println!("{} {}", made == vec!["ebb", "flow"], vec!["ebb", "flow"] == made);

    let nested = vec![made.clone(), vec![]];
    println!("{}", nested == vec![vec!["ebb", "flow"], vec![]]);
    println!("{}", nested != vec![vec!["ebb"], vec!["flow"]]);
    let deeper = vec![nested.clone()];
    println!("{}", deeper == [[vec!["ebb", "flow"], vec![]]]);

    let arr = [String::from("neap")];
    println!("{} {} {}", arr == ["neap"], made[..] == ["ebb", "flow"], made == ["ebb", "flow"]);
    println!("{} {}", made == [String::from("ebb"), String::from("flow")], ["ebb", "flow"] == made[..]);
    println!("{}", &made[1..] == ["flow"]);

    assert_eq!(made, wanted);
    assert_eq!(wanted, made);
    assert_eq!(made, ["ebb", "flow"]);
    assert_eq!(made, vec!["ebb", "flow"]);
    assert_ne!(made, vec!["ebb"]);
    assert_eq!(crew(), vec!["mate", "cook"]);
    assert_eq!(nested, vec![vec!["ebb", "flow"], vec![]], "decks of {}", nested.len());

    let berth = Berth { names: crew(), decks: nested.clone() };
    assert_eq!(berth.names, ["mate", "cook"]);
    assert_eq!(berth.decks[0], wanted);
    println!("{} {}", berth.names == vec!["mate", "cook"], berth.decks == vec![vec!["ebb", "flow"]]);

    let rows = vec![vec![1u8, 2], vec![3]];
    let slices: Vec<&[u8]> = vec![&[1, 2], &[3]];
    let arrays = [[1u8, 2]];
    println!("{} {} {}", rows == slices, rows[..1] == arrays, rows == vec![vec![1, 2], vec![3]]);

    let empty: Vec<String> = Vec::new();
    println!("{} {}", empty == Vec::<&str>::new(), empty == vec![] as Vec<&str>);
    let none: Vec<&str> = vec![];
    println!("{} {}", empty == none, none == made);

    // numbers on the right are still of the type that is on the left
    let bytes: Vec<u8> = vec![200, 250];
    println!("{} {} {}", bytes == vec![200, 250], bytes == [200, 250], bytes[..] == [200, 250]);
    let wide: Vec<Vec<u64>> = vec![vec![5_000_000_000]];
    println!("{}", wide == vec![vec![5_000_000_000]]);

    let word = String::from("tide");
    let borrowed: &str = "tide";
    println!("{} {} {}", word.eq(&borrowed), word.eq("tide"), borrowed.eq(&word));
    println!("{} {} {}", word.ne(&borrowed), word.eq(&word.clone()), borrowed.eq("tide"));
    for item in [String::from("tide"), String::from("race")].iter() {
        if item.eq(&borrowed) {
            println!("found {}", item);
        }
    }
}
