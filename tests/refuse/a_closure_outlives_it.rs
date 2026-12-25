// A closure that borrows a variable cannot be kept for longer than the
// variable is there. Where it is handed back by the function that the
// variable is in, rustc says that the closure may outlive the function, and
// that `move` would have it take the variable; where it is only kept past
// the end of a block, or what hands it back is told by no more than a name
// for a type that is not written out, rustc says what it says of any loan.

struct Lamp<F> {
    lit_for: F,
    wicks: u32,
}

fn shown<F: Fn() -> usize>(f: F) -> F {
    f
}

fn hung<'a, F: Fn() -> usize + 'a>(f: F) -> Box<dyn Fn() -> usize + 'a> {
    Box::new(f)
}

fn nights_more(nights: u32) -> impl Fn(u32) -> u32 {
    |more| more + nights
}

fn length_of_the_log() -> Box<dyn Fn() -> usize> {
    let log = String::from("calm");
    Box::new(|| log.len())
}

fn named_first() -> impl Fn() -> usize {
    let log = String::from("calm");
    let length = || log.len();
    length
}

fn perhaps_a_length() -> Option<Box<dyn Fn() -> usize>> {
    let log = String::from("calm");
    Some(Box::new(|| log.len()))
}

fn each_with_oil(wicks: Vec<String>) -> impl Iterator<Item = usize> {
    let oil = 2;
    wicks.into_iter().map(|w| w.len() + oil)
}

fn turns_of_the_lamp() -> impl FnMut() -> u32 {
    let mut turns = 0;
    || {
        turns += 1;
        turns
    }
}

fn two_logs() -> impl Fn() -> usize {
    let day = String::from("calm");
    let night = String::from("squall");
    || day.len() + night.len()
}

fn named_and_then_hung() -> Box<dyn Fn() -> usize> {
    let log = String::from("calm");
    let length = || log.len();
    Box::new(length)
}

fn shown_as_it_is() -> impl Fn() -> usize {
    let log = String::from("calm");
    shown(|| log.len())
}

fn set_in_a_lamp() -> Lamp<impl Fn() -> usize> {
    let log = String::from("calm");
    Lamp { lit_for: || log.len(), wicks: 2 }
}

fn perhaps_as_it_is() -> Option<impl Fn() -> usize> {
    let log = String::from("calm");
    Some(|| log.len())
}

fn of_what_it_was_given(log: String) -> impl Fn() -> usize {
    || log.len()
}

fn of_a_part_of_it(watch: (String, u32)) -> impl Fn() -> usize {
    || watch.0.len()
}

fn one_way_or_the_other(lit: bool) -> Box<dyn Fn() -> usize> {
    let log = String::from("calm");
    if lit {
        Box::new(|| log.len())
    } else {
        Box::new(|| 0)
    }
}

fn left_early_with_it(lit: bool) -> Box<dyn Fn() -> usize> {
    let log = String::from("calm");
    if lit {
        return Box::new(|| log.len());
    }
    Box::new(|| 1)
}

fn hung_in_a_row() -> Vec<Box<dyn Fn() -> usize>> {
    let log = String::from("calm");
    let mut row: Vec<Box<dyn Fn() -> usize>> = Vec::new();
    row.push(Box::new(|| log.len()));
    row
}

fn the_short_nights() -> impl Iterator<Item = u32> {
    let longest = 7;
    (0..12).filter(|n| *n < longest)
}

fn each_with_oil_for_a_while(wicks: &[String]) -> impl Iterator<Item = usize> + '_ {
    let oil = 2;
    wicks.iter().map(|w| w.len() + oil)
}

fn kept_past_the_block() -> usize {
    let length;
    {
        let log = String::from("calm");
        length = || log.len();
        println!("{}", length());
    }
    length()
}

fn hung_past_the_block() {
    let mut row: Vec<Box<dyn Fn() -> usize>> = Vec::new();
    {
        let log = String::from("calm");
        row.push(Box::new(|| log.len()));
    }
    println!("{}", row.len());
}

fn named_and_then_shown() -> impl Fn() -> usize {
    let log = String::from("calm");
    let length = || log.len();
    shown(length)
}

fn each_named_first() -> impl Iterator<Item = usize> {
    let oil = 2;
    let wicks = vec![3usize, 4];
    let each = wicks.into_iter().map(|w| w + oil);
    each
}

fn hung_by_another() -> Box<dyn Fn() -> usize> {
    let log = String::from("calm");
    hung(|| log.len())
}

fn given_and_named(log: String) -> impl Fn() -> usize {
    let length = || log.len();
    length
}

fn one_of_a_pair() -> (impl Fn() -> usize, u32) {
    let log = String::from("calm");
    (|| log.len(), 1)
}

fn strung<'a>(f: impl Fn() -> usize + 'a) -> Box<dyn Fn() -> usize + 'a> {
    Box::new(f)
}

fn slung<'a, F>(f: F) -> Box<dyn Fn() -> usize + 'a>
where
    F: Fn() -> usize + 'a,
{
    Box::new(f)
}

fn strung_by_another() -> Box<dyn Fn() -> usize> {
    let log = String::from("calm");
    strung(|| log.len())
}

fn slung_by_another() -> Box<dyn Fn() -> usize> {
    let log = String::from("calm");
    slung(|| log.len())
}

fn main() {
    let lamp = set_in_a_lamp();
    println!("{} {}", (lamp.lit_for)(), lamp.wicks);
    println!("{}", nights_more(3)(4));
    println!("{}", length_of_the_log()());
    println!("{}", named_first()());
    println!("{}", perhaps_a_length().is_some());
    println!("{}", each_with_oil(vec![String::from("flax")]).count());
    println!("{}", turns_of_the_lamp()());
    println!("{}", two_logs()());
    println!("{}", named_and_then_hung()());
    println!("{}", shown_as_it_is()());
    println!("{}", perhaps_as_it_is().is_some());
    println!("{}", of_what_it_was_given(String::from("fog"))());
    println!("{}", of_a_part_of_it((String::from("fog"), 2))());
    println!("{}", one_way_or_the_other(true)());
    println!("{}", left_early_with_it(true)());
    println!("{}", hung_in_a_row().len());
    println!("{}", the_short_nights().count());
    println!("{}", each_with_oil_for_a_while(&[String::from("flax")]).count());
    println!("{}", kept_past_the_block());
    hung_past_the_block();
    println!("{}", named_and_then_shown()());
    println!("{}", each_named_first().count());
    println!("{}", hung_by_another()());
    println!("{}", given_and_named(String::from("fog"))());
    println!("{}", one_of_a_pair().1);
    println!("{}", strung_by_another()());
    println!("{}", slung_by_another()());
}
