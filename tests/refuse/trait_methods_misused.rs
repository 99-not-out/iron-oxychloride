// What the traits of the library give is asked for where the type has not
// got the trait, or is handed something of another type: said as rustc says
// it, whichever way the method is named.
use std::cell::RefCell;
use std::collections::hash_map::DefaultHasher;
use std::collections::{BTreeMap, HashMap};
use std::hash::Hash;
use std::rc::Rc;

struct Bare(u8);

#[derive(PartialEq)]
struct Half(f64);

#[derive(Clone)]
struct Wrap<T>(T);

fn cloned() {
    let bare = Bare(1);
    let _again = bare.clone();
}

fn a_row_cloned() {
    let row = vec![Bare(1)];
    let _again = row.clone();
}

fn a_table_cloned() {
    let table: HashMap<u8, Bare> = HashMap::new();
    let _again = table.clone();
}

fn a_box_cloned() {
    let boxed = Box::new(Bare(1));
    let _again = boxed.clone();
}

fn a_derive_that_asks() {
    let wrap = Wrap(Bare(1));
    let _again = wrap.clone();
}

fn made_owned() {
    let row = vec![Bare(1)];
    let _part: Vec<Bare> = row[..].to_owned();
}

fn compared() {
    let _same = Bare(1).eq(&Bare(2));
}

fn compared_in_a_cell() {
    let cell = RefCell::new(Bare(1));
    let _same = cell.eq(&cell);
}

fn compared_behind_a_pointer() {
    let (one, two) = (Rc::new(Bare(1)), Rc::new(Bare(2)));
    let _same = one.eq(&two);
}

fn compared_with_another_type() {
    let _same = vec![1, 2].eq(&vec!["a"]);
}

fn text_with_a_number() {
    let _same = "a".to_string().eq(&3);
}

fn a_number_with_another() {
    let _same = 1.eq(&1.5);
}

fn ordered() {
    let _order = Half(1.0).cmp(&Half(2.0));
}

fn the_larger() {
    let _most = Half(1.0).max(Half(2.0));
}

fn floats_ordered() {
    let _order = 1.5f64.cmp(&2.5);
}

fn a_map_of_floats_ordered() {
    let map: BTreeMap<u8, f64> = BTreeMap::new();
    let _order = map.cmp(&map);
}

fn shown() {
    let _text = Bare(1).to_string();
}

fn a_row_shown() {
    let _text = vec![1].to_string();
}

fn fed_to_a_hasher() {
    let mut hasher = DefaultHasher::new();
    1.5f64.hash(&mut hasher);
}

fn by_the_trait() {
    let _again = Clone::clone(&Bare(1));
    let _text = ToString::to_string(&Bare(1));
    let _most = Ord::max(1.5, 2.5);
}

fn by_the_trait_and_by_value() {
    let _again = Clone::clone(3u8);
}

fn by_the_trait_and_the_type() {
    let _again = <Bare as Clone>::clone(&Bare(1));
    let _same = <u8 as PartialEq<str>>::eq(&1, "a");
}

fn main() {}
