// What the library says in Rust (docs/adr/0026): ten of its functions are
// written in its own text, and are compiled as a program's are, for each set
// of types that a program calls them with.

use std::cmp;

#[derive(Debug, Clone, PartialEq)]
struct Bale {
    tag: String,
    kilos: u32,
}

fn bale(tag: &str, kilos: u32) -> Bale {
    Bale { tag: tag.to_string(), kilos }
}

fn kilos_of(text: &str) -> Result<u32, String> {
    text.trim().parse::<u32>().map_err(|why| format!("{text:?}: {why}"))
}

// what is thrown away says so
struct Chime(&'static str);

impl Drop for Chime {
    fn drop(&mut self) {
        println!("  chime {} is over", self.0);
    }
}

fn or_else_of_a_result() {
    let again: Result<u32, String> = kilos_of("x12").or_else(|_| kilos_of(" 12 "));
    let counted: Result<u32, usize> = kilos_of("none").or_else(|why| Err(why.len()));
    let never: Result<u32, String> = kilos_of("7").or_else(|_| -> Result<u32, String> { unreachable!() });
    println!("{again:?} {counted:?} {never:?}");
    let rung: Result<Chime, Chime> = Err(Chime("first")).or_else(|was| {
        println!("  made of {}", was.0);
        Ok(Chime("second"))
    });
    println!("{}", rung.is_ok());
}

fn is_none_or_of_an_option() {
    let light = Some(bale("tea", 40));
    let nothing: Option<Bale> = None;
    println!(
        "{} {} {}",
        light.clone().is_none_or(|b| b.kilos < 50),
        light.clone().is_none_or(|b| b.kilos > 50),
        nothing.is_none_or(|b| b.kilos > 50)
    );
    let loud = Some(Chime("asked")).is_none_or(|chime| chime.0.len() == 5);
    println!("{loud}");
}

fn take_if_of_an_option() {
    let mut held = Some(bale("salt", 90));
    let left = held.take_if(|b| b.kilos < 50);
    println!("{left:?} {held:?}");
    let taken = held.take_if(|b| {
        b.kilos += 1;
        b.kilos > 90
    });
    println!("{taken:?} {held:?}");
    let mut empty: Option<u8> = None;
    println!("{:?}", empty.take_if(|_| true));
    let mut bell = Some(Chime("held"));
    let gone = bell.take_if(|chime| chime.0.starts_with('h'));
    println!("{} {}", gone.is_some(), bell.is_none());
}

fn of_a_slice() {
    let weights = [3u32, 8, 8, 15, 22, 40];
    println!(
        "{} {} {}",
        weights.partition_point(|&w| w < 8),
        weights.partition_point(|&w| w < 100),
        weights.partition_point(|&w| w < 1)
    );
    let stack = vec![bale("a", 1), bale("b", 2), bale("c", 2)];
    println!("{}", stack.partition_point(|b| b.kilos < 2));
    println!("{} {} {}", weights.is_sorted(), [2, 1].is_sorted(), Vec::<f64>::new().is_sorted());
    println!("{} {} {}", [1.0, f64::NAN, 2.0].is_sorted(), ["b", "a"].is_sorted(), stack[..1].is_sorted_by_key_free());
    println!(
        "{} {} {}",
        weights.starts_with(&[3, 8]),
        weights.starts_with(&[]),
        weights.starts_with(&[8])
    );
    println!(
        "{} {} {}",
        weights.ends_with(&[22, 40]),
        weights.ends_with(&weights),
        stack.ends_with(&[bale("c", 2)])
    );
    let longer = vec![3u32, 8, 8, 15, 22, 40, 41];
    println!("{} {}", weights.starts_with(&longer), weights.ends_with(&longer));
    let words = vec!["ebb".to_string(), "flow".to_string()];
    println!("{} {}", words.starts_with(&["ebb".to_string()]), words.is_sorted());
}

// (a method of the program's own on a slice, beside the library's)
trait Singly {
    fn is_sorted_by_key_free(&self) -> bool;
}

impl Singly for [Bale] {
    fn is_sorted_by_key_free(&self) -> bool {
        self.len() < 2
    }
}

fn the_greater_and_the_less() {
    let heavy = cmp::max_by(bale("oak", 70), bale("elm", 70), |a, b| a.kilos.cmp(&b.kilos));
    let small = cmp::min_by(bale("oak", 70), bale("elm", 70), |a, b| a.kilos.cmp(&b.kilos));
    println!("{} {}", heavy.tag, small.tag);
    println!(
        "{} {}",
        cmp::max_by(2.5, -3.5, |a: &f64, b: &f64| a.abs().total_cmp(&b.abs())),
        cmp::min_by("pear", "fig", |a, b| a.len().cmp(&b.len()))
    );
    let rung = std::cmp::max_by(Chime("low"), Chime("high"), |a, b| a.0.len().cmp(&b.0.len()));
    println!("{}", rung.0);
}

fn the_next_power_of_two() {
    println!(
        "{} {} {} {}",
        0u32.next_power_of_two(),
        1u8.next_power_of_two(),
        5usize.next_power_of_two(),
        64u64.next_power_of_two()
    );
    println!("{} {}", 65u16.next_power_of_two(), ((1u128 << 100) + 1).next_power_of_two());
    let sizes: Vec<usize> = [0usize, 3, 17, 1000].iter().map(|n| n.next_power_of_two()).collect();
    println!("{sizes:?}");
}

fn main() {
    or_else_of_a_result();
    is_none_or_of_an_option();
    take_if_of_an_option();
    of_a_slice();
    the_greater_and_the_less();
    the_next_power_of_two();
}
