// A closure that writes through a `&mut` which is not itself declared `mut`
// cannot borrow the reference to write to it: it is lent what the reference
// refers to, for itself alone. rustc has words of its own for that: the
// closure "requires unique access".

struct Mill {
    sacks: Vec<u32>,
    flour: u32,
    miller: String,
}

impl Mill {
    fn grind(&mut self, weight: u32) {
        self.flour += weight;
    }

    fn stock(&self) -> usize {
        self.sacks.len()
    }

    fn ground_as_they_are_counted(&mut self) {
        self.sacks.iter().for_each(|s| self.grind(*s));
    }

    fn counted_while_it_grinds(&mut self) {
        let mut tip = |weight: u32| self.flour += weight;
        let sacks = self.stock();
        tip(sacks as u32);
    }

    fn counted_while_one_is_named(&mut self) {
        let miller = &mut self.miller;
        let count = || println!("{}", self.stock());
        count();
        miller.push('!');
    }
}

fn set_while_it_grinds(mill: &mut Mill) {
    let mut tip = || mill.flour += 1;
    mill.flour = 0;
    tip();
}

fn read_while_it_grinds(mill: &mut Mill) {
    let mut tip = || mill.flour += 1;
    let flour = mill.flour;
    tip();
    println!("{}", flour);
}

fn two_that_grind(mill: &mut Mill) {
    let mut tip = || mill.flour += 1;
    let mut tip_two = || mill.flour += 2;
    tip();
    tip_two();
}

fn ground_while_it_is_set(mill: &mut Mill) {
    let flour = &mut mill.flour;
    let mut tip = || mill.flour += 1;
    tip();
    *flour = 0;
}

fn ground_twice_over(mill: &mut Mill) {
    let mut tip = || mill.grind(1);
    mill.grind(2);
    tip();
}

fn counted_by_another(mill: &mut Mill) {
    let mut tip = || mill.grind(1);
    let count = || mill.stock();
    tip();
    count();
}

fn ground_while_another_counts(mill: &mut Mill) {
    let count = || mill.stock();
    let mut tip = || mill.grind(1);
    count();
    tip();
}

fn lent_anew_while_it_grinds(mill: &mut Mill) {
    let mut tip = || mill.flour += 1;
    let again = &mut *mill;
    tip();
    again.flour = 3;
}

fn filled_as_it_is_gone_over(sacks: &mut Vec<u32>) {
    sacks.iter().for_each(|s| sacks.push(*s));
}

fn sifted_by_its_own_length(sacks: &mut Vec<u32>) {
    sacks.retain(|s| *s as usize > sacks.len());
}

fn given_away_while_it_grinds(mill: &mut Mill) {
    let mut tip = || {
        mill.flour += 1;
    };
    drop(mill);
    tip();
}

fn counted_while_it_grinds(mut mill: &mut Mill) {
    let mut tip = || mill.flour += 1;
    let sacks = mill.stock();
    tip();
    println!("{}", sacks);
    mill = &mut *mill;
    mill.flour = 0;
}

fn measured_while_it_fills(sacks: &mut Vec<u32>) {
    let mut fill = || sacks.push(1);
    let length = sacks.len();
    fill();
    println!("{}", length);
}

fn put_by<T>(thing: T) -> T {
    thing
}

fn handed_on_while_it_grinds(mill: &mut Mill) {
    let mut tip = || mill.flour += 1;
    let other = put_by(mill);
    tip();
    other.flour = 2;
}

fn wrapped_while_it_grinds(mill: &mut Mill) {
    let mut tip = || mill.flour += 1;
    let other = Some(mill);
    tip();
    println!("{}", other.is_some());
}

fn main() {
    let mut mill = Mill { sacks: vec![50, 25], flour: 0, miller: String::from("Wat") };
    mill.ground_as_they_are_counted();
    mill.counted_while_it_grinds();
    mill.counted_while_one_is_named();
    set_while_it_grinds(&mut mill);
    read_while_it_grinds(&mut mill);
    two_that_grind(&mut mill);
    ground_while_it_is_set(&mut mill);
    ground_twice_over(&mut mill);
    counted_by_another(&mut mill);
    ground_while_another_counts(&mut mill);
    lent_anew_while_it_grinds(&mut mill);
    filled_as_it_is_gone_over(&mut mill.sacks);
    sifted_by_its_own_length(&mut mill.sacks);
    given_away_while_it_grinds(&mut mill);
    counted_while_it_grinds(&mut mill);
    measured_while_it_fills(&mut mill.sacks);
    handed_on_while_it_grinds(&mut mill);
    wrapped_while_it_grinds(&mut mill);
}
