// What a function hands back may hold what it was lent. Which of its
// arguments, its signature says: by the lifetimes that are named there, or,
// where none is, by the rules for leaving them out. And what it is lent to
// write to may be given what the others hold.

struct Sorter<'a> {
    town: &'a str,
    done: usize,
}

impl<'a> Sorter<'a> {
    fn label(&self) -> &str {
        self.town
    }

    fn next(&mut self) {
        self.done += 1;
    }

    fn redirect(&mut self, town: &'a str) {
        self.town = town;
    }
}

struct Rack<T> {
    slots: Vec<T>,
}

impl<T> Rack<T> {
    fn file(&mut self, item: T) {
        self.slots.push(item);
    }

    fn front(&self) -> Option<&T> {
        self.slots.first()
    }

    fn front_mut(&mut self) -> &mut T {
        &mut self.slots[0]
    }

    fn held(&self) -> usize {
        self.slots.len()
    }
}

fn fallback<'a>(names: &'a [String], spare: &'a str) -> &'a str {
    match names.first() {
        Some(name) => name.as_str(),
        None => spare,
    }
}

fn town_of(address: &str) -> &str {
    address.rsplit(", ").next().unwrap_or(address)
}

fn either<T>(one: T, _other: T) -> T {
    one
}

fn head<T>(row: &Vec<T>) -> &T {
    &row[0]
}

fn head_mut(row: &mut Vec<u32>) -> &mut u32 {
    &mut row[0]
}

fn pin<'a>(board: &mut Vec<&'a str>, note: &'a str) {
    board.push(note);
}

fn posted_on() {
    let mut address = String::new();
    address.push_str("4 Mill Lane, Otley");
    let town = town_of(&address);
    address.push_str(", Yorkshire");
    println!("{}", town);
}

fn one_of_them_gone() -> usize {
    let spare = String::from("Otley");
    let kept;
    {
        let homes = vec![String::from("Ilkley")];
        kept = fallback(&homes, &spare);
    }
    kept.len()
}

fn the_same_one_twice() -> usize {
    let kept;
    {
        let town = String::from("Ilkley");
        kept = either(&town, &town);
    }
    kept.len()
}

fn first_weight_kept() {
    let mut weights = vec![12u32];
    let first = head(&weights);
    weights.push(30);
    println!("{}", first);
}

fn first_weight_changed() {
    let mut weights = vec![12u32];
    let first = head_mut(&mut weights);
    weights.push(30);
    *first += 1;
}

fn pinned_and_gone() -> usize {
    let mut board = Vec::new();
    {
        let note = String::from("back at two");
        pin(&mut board, &note);
    }
    board.len()
}

fn labelled_too_late() {
    let town = String::from("Otley");
    let label;
    {
        let sorter = Sorter { town: &town, done: 0 };
        label = sorter.label();
    }
    println!("{}", label);
}

fn labelled_then_moved_on() {
    let town = String::from("Otley");
    let mut sorter = Sorter { town: &town, done: 0 };
    let label = sorter.label();
    sorter.next();
    println!("{}", label);
}

fn redirected_to_nowhere() {
    let town = String::from("Otley");
    let mut sorter = Sorter { town: &town, done: 0 };
    {
        let other = String::from("Ilkley");
        sorter.redirect(&other);
    }
    sorter.next();
}

fn filed_and_gone() -> usize {
    let mut rack = Rack { slots: Vec::new() };
    {
        let letter = String::from("Dear Ada");
        rack.file(letter.as_str());
    }
    rack.held()
}

fn front_then_filed() {
    let mut rack = Rack { slots: vec![7u32] };
    let front = rack.front();
    rack.file(8);
    println!("{:?}", front);
}

fn front_being_changed() {
    let mut rack = Rack { slots: vec![7u32] };
    let front = rack.front_mut();
    let held = rack.held();
    *front += held as u32;
}

fn handed_back_through_it() -> &'static str {
    let towns = vec![String::from("Otley")];
    fallback(&towns, "Ilkley")
}

fn handed_back_by_a_name(other: &str) -> &str {
    let towns = vec![String::from("Otley")];
    let chosen = fallback(&towns, other);
    chosen
}

fn main() {
    posted_on();
    println!("{}", one_of_them_gone());
    println!("{}", the_same_one_twice());
    first_weight_kept();
    first_weight_changed();
    println!("{}", pinned_and_gone());
    labelled_too_late();
    labelled_then_moved_on();
    redirected_to_nowhere();
    println!("{}", filed_and_gone());
    front_then_filed();
    front_being_changed();
    println!("{}", handed_back_through_it());
    println!("{}", handed_back_by_a_name("Ilkley"));
}
