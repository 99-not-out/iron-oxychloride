// Ranges of characters: `'a'..='e'` steps through the characters between, as a range of
// integers steps through the numbers. And `contains`, which asks a range written in place
// whether something lies in it.
fn is_digit(c: char) -> bool {
    ('0'..='9').contains(&c)
}

fn shift(c: char, by: u8) -> char {
    if ('a'..='z').contains(&c) {
        ('a'..='z').cycle().skip((c as u8 - b'a' + by) as usize).next().unwrap()
    } else {
        c
    }
}

fn main() {
    // in a `for`, with and without the last one
    for c in 'a'..='e' {
        print!("{}", c);
    }
    println!();
    for c in 'w'..'z' {
        print!("{} ", c);
    }
    println!();

    // as an iterator: collected, mapped, counted, reversed, stepped over
    let consonants: String = ('a'..='z').filter(|c| !"aeiou".contains(*c)).collect();
    println!("{}", consonants);
    let capitals: Vec<char> = ('a'..'e').map(|c| c.to_ascii_uppercase()).collect();
    println!("{:?}", capitals);
    println!("{}", ('a'..='z').count());
    println!("{}", ('0'..='9').rev().collect::<String>());
    println!("{:?}", ('A'..='Z').step_by(5).collect::<Vec<_>>());
    println!("{:?}", ('a'..='z').position(|c| c == 'k'));
    println!("{:?} {:?}", ('x'..'x').next(), ('x'..='x').next());
    println!("{:?}", ('z'..'a').collect::<Vec<char>>());
    let mut few = '7'..='9';
    println!("{:?} {:?} {:?} {:?}", few.next(), few.next(), few.next(), few.next());
    println!("{}", "hal".chars().map(|c| shift(c, 1)).collect::<String>());

    // not only letters: Greek, and across the gap in Unicode where no characters are
    println!("{}", ('α'..='ω').collect::<String>());
    let around: Vec<u32> = ('\u{D7FE}'..='\u{E001}').map(|c| c as u32).collect();
    println!("{:?}", around);
    println!("{:?}", ('\u{D7FE}'..='\u{E001}').rev().map(|c| c as u32).collect::<Vec<_>>());
    println!("{}", ('\u{D7FF}'..'\u{E000}').count());
    println!("{} {}", ('\u{0}'..=char::MAX).count(), char::MAX as u32);

    // with no end: every character from there on, for as long as something asks
    let labels: Vec<(char, &str)> = ('a'..).zip(["anchor", "buoy", "chart"]).collect();
    println!("{:?}", labels);
    for (mark, n) in ('A'..).zip(1..=3) {
        print!("{}{} ", mark, n);
    }
    println!();

    // the ends can be anything that is a char
    let first = "kelp".chars().next().unwrap();
    let last = char::from(b'k' + 4);
    println!("{}", (first..=last).collect::<String>());

    // contains: is it in the range?
    let c = 'm';
    println!("{} {} {}", ('a'..='z').contains(&c), ('a'..'m').contains(&c), ('n'..).contains(&c));
    println!("{}", "a1b22c".chars().filter(|&c| is_digit(c)).count());
    // (numbers too, whole or not, and with either end left open)
    let reading = 7;
    let low = 3;
    println!("{} {} {}", (low..10).contains(&reading), (low..7).contains(&reading), (low..=7).contains(&reading));
    println!("{} {} {}", (8..).contains(&reading), (..8).contains(&reading), (..=6).contains(&reading));
    println!("{} {}", (0.0..1.0).contains(&0.25), (0.0..1.0).contains(&1.0));
    let readings = [2u8, 9, 4, 12];
    println!("{:?}", readings.iter().filter(|r| (3..=9).contains(*r)).collect::<Vec<_>>());
    println!("{}", !(1..=3).contains(&(reading - low)));

    // taken from both ends at once, a range meets itself in the middle
    let mut ends = 'k'..='o';
    println!("{:?} {:?} {:?}", ends.next(), ends.next_back(), ends.next_back());
    println!("{:?} {:?} {:?} {:?}", ends.next(), ends.next(), ends.next(), ends.next_back());
    let mut counted = 1..=4;
    println!("{:?} {:?} {:?}", counted.next_back(), counted.next(), counted.collect::<Vec<i32>>());
    let berths = vec!["bow", "waist", "stern"];
    let mut walk = berths.iter();
    println!("{:?} {:?} {:?} {:?}", walk.next_back(), walk.next(), walk.next_back(), walk.next_back());
}
