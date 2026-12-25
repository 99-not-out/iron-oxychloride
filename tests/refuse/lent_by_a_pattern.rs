// A pattern can borrow what it is matched against: a variable written with
// `ref` or `ref mut` is a reference to the part that it names, and so is one
// in a pattern that is matched against what a reference refers to. The part
// is lent from where the variable is written, for as long as it is used.

struct Watch {
    spring: Option<String>,
    ticks: u32,
}

struct Case {
    glass: i32,
    back: i32,
}

enum Part {
    Wheel(f32),
    Spring { turns: f32 },
}

impl Watch {
    fn unsprung_while_it_is_wound(&mut self) {
        match self.spring {
            Some(ref mut maker) => {
                self.spring = None;
                maker.push('!');
            }
            None => {}
        }
    }
}

fn emptied_while_one_is_named() {
    let mut slot = Some(String::from("fusee"));
    if let Some(ref name) = slot {
        slot = None;
        println!("{}", name);
    }
}

fn shown_while_one_is_changed() {
    let mut slot = Some(String::from("fusee"));
    if let Some(ref mut name) = slot {
        println!("{:?}", slot);
        name.push('!');
    }
}

fn through_what_was_lent(slot: &mut Option<String>) {
    if let Some(name) = slot {
        *slot = None;
        name.push('!');
    }
}

fn through_a_reference_kept() {
    let mut local = Some(String::from("fusee"));
    let lent = &mut local;
    if let Some(name) = lent {
        local = None;
        name.push('!');
    }
}

fn the_same_side_twice() {
    let mut pair = (1, 2);
    let (ref mut hours, _) = pair;
    let (ref mut again, _) = pair;
    *hours += 1;
    *again += 1;
}

fn named_by_a_let() {
    let mut ticks = 1;
    let ref seen = ticks;
    ticks = 2;
    println!("{}", seen);
}

fn for_as_long_as_there_is_one() {
    let mut top = Some(1);
    while let Some(ref mut turns) = top {
        top = None;
        *turns += 1;
    }
}

fn given_away_while_one_is_named() {
    let slot = Some(String::from("fusee"));
    match slot {
        Some(ref name) => {
            drop(slot);
            println!("{}", name);
        }
        None => {}
    }
}

fn handed_back_by_name() -> &'static str {
    let slot = Some(String::from("fusee"));
    match slot {
        Some(ref name) => name,
        None => "",
    }
}

fn one_field_named() {
    let mut case = Case { glass: 1, back: 2 };
    let Case { ref mut glass, .. } = case;
    case.glass = 5;
    *glass += 1;
    println!("{}", case.back);
}

fn a_part_of_what_was_lent(part: &mut Part) {
    match part {
        Part::Wheel(teeth) => {
            *part = Part::Wheel(0.0);
            *teeth += 1.0;
        }
        Part::Spring { turns } => {
            *turns += 1.0;
        }
    }
}

fn the_whole_of_it_named() {
    let mut slot = Some(3);
    if let ref whole @ Some(_) = slot {
        slot = None;
        println!("{:?}", whole);
    }
}

fn through_a_star(pair: &mut (String, u32)) {
    match *pair {
        (ref mut maker, _) => {
            pair.0 = String::new();
            maker.push('!');
        }
    }
}

fn taken_apart_by_a_let(watch: &mut Watch) {
    let Watch { spring, ticks } = watch;
    watch.ticks += 1;
    *ticks += 1;
    println!("{:?}", spring);
}

fn taken_apart_where_it_is_lent() {
    let mut own = Watch { spring: None, ticks: 1 };
    let Watch { spring, .. } = &own;
    own.ticks = 2;
    println!("{:?}", spring);
}

fn kept_by_what_the_match_gave() {
    let mut slot = Some(String::from("fusee"));
    let name = match slot {
        Some(ref name) => name,
        None => return,
    };
    slot = None;
    println!("{}", name);
}

fn or_else_it_leaves() {
    let mut slot = Some(String::from("fusee"));
    let Some(ref name) = slot else { return };
    slot = None;
    println!("{}", name);
}

fn taken_while_one_is_named(slot: &mut Option<String>) {
    let Some(name) = slot else { return };
    slot.take();
    name.push('!');
}

fn one_inside_another() {
    let mut nested = Some((String::from("fusee"), 3));
    if let Some((ref name, _)) = nested {
        nested = None;
        println!("{}", name);
    }
}

fn one_way_or_the_other() {
    let mut reading: Result<u32, u32> = Ok(1);
    match reading {
        Ok(ref mut n) | Err(ref mut n) => {
            reading = Err(0);
            *n += 1;
        }
    }
}

fn kept_past_the_block() {
    let kept;
    {
        let slot = Some(String::from("fusee"));
        match slot {
            Some(ref name) => kept = name,
            None => return,
        }
    }
    println!("{}", kept);
}

fn the_first_of_a_row() {
    let mut row = [1, 2, 3];
    if let [ref mut first, ..] = row {
        row = [0, 0, 0];
        *first += 1;
    }
}

fn main() {
    let mut watch = Watch { spring: Some(String::from("Maud")), ticks: 0 };
    watch.unsprung_while_it_is_wound();
    emptied_while_one_is_named();
    shown_while_one_is_changed();
    through_what_was_lent(&mut watch.spring);
    through_a_reference_kept();
    the_same_side_twice();
    named_by_a_let();
    for_as_long_as_there_is_one();
    given_away_while_one_is_named();
    println!("{}", handed_back_by_name());
    one_field_named();
    a_part_of_what_was_lent(&mut Part::Wheel(8.0));
    a_part_of_what_was_lent(&mut Part::Spring { turns: 2.0 });
    the_whole_of_it_named();
    through_a_star(&mut (String::new(), 1));
    taken_apart_by_a_let(&mut watch);
    taken_apart_where_it_is_lent();
    kept_by_what_the_match_gave();
    or_else_it_leaves();
    taken_while_one_is_named(&mut watch.spring);
    one_inside_another();
    one_way_or_the_other();
    kept_past_the_block();
    the_first_of_a_row();
}
