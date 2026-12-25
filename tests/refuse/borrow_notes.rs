// What is said of a loan that is broken: where it was made, what broke it,
// and where it is used afterwards. (The words are rustc's; see the .said file.)

struct Bakery {
    loaves: Vec<u32>,
    baker: String,
}

impl Bakery {
    fn sell(&mut self, loaf: u32) {
        self.loaves.retain(|l| *l != loaf);
    }

    fn sold_as_they_are_counted(&mut self) {
        self.loaves.iter().for_each(|l| self.sell(*l));
    }
}

fn proved_twice() {
    let mut dough = vec![3, 1];
    let first = &mut dough;
    let second = &mut dough;
    first.push(4);
    second.push(1);
}

fn kneaded_while_it_is_read() {
    let mut loaves = vec![1, 2];
    let first = &loaves[0];
    loaves.push(3);
    println!("{}", first);
}

fn read_by_what_is_added() {
    let mut loaves = vec![1, 2];
    let first = &mut loaves;
    let count = loaves.len();
    first.insert(0, count);
}

fn set_while_it_is_lent() {
    let mut oven = 200;
    let heat = &oven;
    oven = 220;
    println!("{}", heat);
}

fn sold_while_it_is_lent() {
    let dough = String::from("rye");
    let lent = &dough;
    drop(dough);
    println!("{}", lent);
}

fn weighed_while_it_rises() {
    let mut oven = 200;
    let heat = &mut oven;
    let now = oven;
    *heat += now;
}

fn gone_too_soon() {
    let kept;
    {
        let dough = String::from("rye");
        kept = &dough;
    }
    println!("{}", kept);
}

fn made_and_gone() {
    let crumb: &str = String::from("rye").as_str();
    println!("{}", crumb);
}

fn handed_back() -> &'static String {
    let dough = String::from("rye");
    &dough
}

fn a_part_handed_back() -> &'static str {
    let dough = String::from("rye");
    dough.trim()
}

fn one_for_each_turn() {
    let mut loaves = vec![1];
    let mut all: Vec<&mut Vec<u32>> = Vec::new();
    for _ in 0..2 {
        all.push(&mut loaves);
    }
    println!("{}", all.len());
}

fn counted_while_one_fills() {
    let mut loaves = vec![1];
    let mut bake = || loaves.push(2);
    println!("{}", loaves.len());
    bake();
}

fn all_of_it_after_all() {
    let mut shelf = (vec![1], vec![2]);
    let mut stack = || {
        let n = shelf.1.len();
        shelf.0.push(n as u32);
        println!("{:?}", shelf);
    };
    let other = &shelf.0;
    stack();
    println!("{:?}", other);
}

fn each_asks_for_all(bakery: &mut Bakery) {
    let mut sell = || bakery.sell(1);
    let mut sell_two = || bakery.sell(2);
    sell();
    sell_two();
}

fn named_while_one_sells(bakery: &mut Bakery) {
    let mut sell = || bakery.sell(1);
    let name = bakery.baker.len();
    sell();
    println!("{}", name);
}

fn kept_for_later() -> Box<dyn Fn() -> usize> {
    let dough = String::from("rye");
    Box::new(|| dough.len())
}

fn kept_by_what_goes_over(loaves: Vec<u32>) -> impl Iterator<Item = u32> {
    let extra = 2;
    loaves.into_iter().map(|l| l + extra)
}

fn kept_under_a_name() -> impl Fn() -> usize {
    let dough = String::from("rye");
    let weigh = || dough.len();
    weigh
}

fn kept_for_a_while(loaves: &[u32]) -> impl Iterator<Item = u32> + '_ {
    let extra = 2;
    loaves.iter().map(|l| l + extra)
}

fn named_past_the_block() {
    let kept;
    {
        let order = (String::from("rye"), 2);
        let (ref kind, _) = order;
        kept = kind;
    }
    println!("{}", kept);
}

fn kneaded<'a>(batch: &'a mut Vec<&'a str>) -> usize {
    batch.len()
}

fn counted_after_all() -> usize {
    let mut batch = vec!["rye"];
    let n = kneaded(&mut batch);
    n + batch.len()
}

fn tipped_out_after_all() -> usize {
    let mut batch = vec!["rye"];
    let n = kneaded(&mut batch);
    let tin = batch;
    n + tin.len()
}

fn named_and_then_set() {
    let mut order = Some(String::from("rye"));
    if let Some(ref kind) = order {
        order = None;
        println!("{}", kind);
    }
}

fn main() {
    let mut bakery = Bakery { loaves: vec![1, 2], baker: String::from("Maud") };
    bakery.sold_as_they_are_counted();
    proved_twice();
    kneaded_while_it_is_read();
    read_by_what_is_added();
    set_while_it_is_lent();
    sold_while_it_is_lent();
    weighed_while_it_rises();
    gone_too_soon();
    made_and_gone();
    println!("{} {}", handed_back(), a_part_handed_back());
    one_for_each_turn();
    counted_while_one_fills();
    all_of_it_after_all();
    each_asks_for_all(&mut bakery);
    named_while_one_sells(&mut bakery);
    println!("{}", kept_for_later()());
    println!("{}", kept_by_what_goes_over(vec![1]).count());
    println!("{}", kept_under_a_name()());
    println!("{}", kept_for_a_while(&[1]).count());
    named_past_the_block();
    println!("{} {}", counted_after_all(), tipped_out_after_all());
    named_and_then_set();
}
