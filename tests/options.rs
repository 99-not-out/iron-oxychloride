// Option and Result: transpose, and the methods that fill an Option in place.
use std::num::ParseIntError;

#[derive(Debug, Clone, PartialEq)]
enum Berth {
    Quay(u8),
    Anchorage,
}

#[derive(Debug)]
struct Tug {
    name: String,
    lines: u8,
}

// Option<Result<..>> to Result<Option<..>>: a field left out is fine, a bad one is an error
fn draught(field: Option<&str>) -> Result<Option<u32>, ParseIntError> {
    field.map(|text| text.trim().parse::<u32>()).transpose()
}

// and back again
fn flipped(r: Result<Option<i8>, String>) -> Option<Result<i8, String>> {
    r.transpose()
}

fn main() {
    println!("{:?}", draught(Some(" 12 ")));
    println!("{:?}", draught(None));
    println!("{:?}", draught(Some("deep")));
    println!("{:?} {:?} {:?}", flipped(Ok(Some(-4))), flipped(Ok(None)), flipped(Err("fog".to_string())));

    // insert fills the option whatever was in it, and hands back the new value
    let mut berth: Option<Berth> = Some(Berth::Anchorage);
    let given = berth.insert(Berth::Quay(3));
    println!("{:?}", given);
    *given = Berth::Quay(4);
    println!("{:?}", berth);

    // get_or_insert fills only an empty one
    let mut spare: Option<Berth> = None;
    let first = spare.get_or_insert(Berth::Quay(9));
    println!("{:?}", first);
    println!("{:?}", spare);
    let again = spare.get_or_insert(Berth::Anchorage);
    println!("{:?}", again);
    println!("{:?} {}", spare, spare == Some(Berth::Quay(9)));

    // what comes back is the value inside the option: changing it changes the option
    let mut count: Option<u32> = None;
    *count.get_or_insert(10) += 5;
    println!("{:?}", count);
    *count.get_or_insert(100) += 1;
    println!("{:?}", count);
    *count.insert(2) *= 21;
    println!("{:?}", count);

    // an option that was copied is another option
    let original = Some(1u32);
    let mut copy = original;
    *copy.get_or_insert(0) += 1;
    *copy.as_mut().unwrap() += 10;
    println!("{:?} {:?}", original, copy);

    // get_or_insert_with runs its closure only when there is nothing there
    let mut calls = 0;
    let mut tug: Option<Tug> = None;
    for _ in 0..3 {
        let t = tug.get_or_insert_with(|| {
            calls += 1;
            Tug { name: String::from("Marit"), lines: 0 }
        });
        t.lines += 2;
    }
    println!("{:?} after {} call(s)", tug, calls);

    let mut label: Option<String> = None;
    label.get_or_insert_with(String::new).push_str("tow");
    label.get_or_insert_with(|| String::from("never")).push('s');
    println!("{:?}", label);

    // in a field
    struct Dock {
        tug: Option<Tug>,
        visits: Option<u16>,
    }
    let mut dock = Dock { tug: None, visits: None };
    dock.tug.get_or_insert(Tug { name: String::from("Odd"), lines: 1 }).lines += 3;
    *dock.visits.get_or_insert_with(|| 40) += 2;
    println!("{:?} {:?}", dock.tug, dock.visits);
}
