// A map's entry: the place where a key is, or where it would go.

use std::collections::HashMap;

fn listed<V: Clone + Ord>(map: &HashMap<&'static str, V>) -> Vec<(&'static str, V)> {
    let mut entries: Vec<(&str, V)> = map.iter().map(|(k, v)| (*k, v.clone())).collect();
    entries.sort();
    entries
}

fn main() {
    let soundings = [("north", 14), ("bar", 3), ("north", 19), ("bar", 2), ("spit", 7), ("north", 6)];

    // the deepest water found at each mark: what is there, or else this one
    let mut deepest: HashMap<&str, i32> = HashMap::new();
    for (mark, fathoms) in soundings {
        let most = deepest.entry(mark).or_insert(fathoms);
        if fathoms > *most {
            *most = fathoms;
        }
    }
    println!("{:?}", listed(&deepest));

    // every sounding, under its mark: the value is a Vec, changed where it lies
    let mut taken: HashMap<&str, Vec<i32>> = HashMap::new();
    for (mark, fathoms) in soundings {
        taken.entry(mark).or_insert_with(Vec::new).push(fathoms);
    }
    println!("{:?}", listed(&taken));

    // how many at each: a number that starts from its default
    let mut times: HashMap<&str, usize> = HashMap::new();
    for (mark, _) in soundings {
        *times.entry(mark).or_default() += 1;
    }
    println!("{:?}", listed(&times));
    let mut names: HashMap<&str, String> = HashMap::new();
    names.entry("bar").or_default().push_str("Bar");
    names.entry("bar").or_default().push_str(" Sand");
    println!("{:?}", names);

    // or_insert works out its value whether or not it is wanted;
    // or_insert_with only when it is
    let mut made = 0;
    let mut next = || {
        made += 1;
        made * 100
    };
    let mut ids: HashMap<&str, i32> = HashMap::new();
    ids.entry("north").or_insert(next());
    ids.entry("north").or_insert(next());
    ids.entry("spit").or_insert_with(|| next());
    ids.entry("spit").or_insert_with(|| next());
    ids.entry("bar").or_insert(next());
    println!("{:?} {}", listed(&ids), made);

    // changed if it is there, and put there if it is not
    let mut visits: HashMap<&str, u8> = HashMap::new();
    for mark in ["spit", "bar", "spit", "spit"] {
        visits.entry(mark).and_modify(|n| *n += 10).or_insert(1);
    }
    println!("{:?}", listed(&visits));
    let mut logs: HashMap<&str, Vec<&str>> = HashMap::new();
    logs.entry("spit").and_modify(|lines| lines.push("never")).or_insert_with(|| vec!["first"]);
    logs.entry("spit").and_modify(|lines| lines.push("second")).or_insert_with(|| vec!["never"]);
    println!("{:?}", logs);

    // the key decides what goes in
    let mut lengths: HashMap<&str, usize> = HashMap::new();
    for mark in ["north", "bar"] {
        lengths.entry(mark).or_insert_with_key(|name| name.len());
    }
    println!("{:?}", listed(&lengths));
    println!("{:?}", lengths.entry("fairway").key());
    println!("{}", lengths.len());

    // the reference an entry gives lasts as long as it is used
    let depth = deepest.entry("wreck").or_insert(30);
    *depth -= 5;
    *depth *= 2;
    println!("{:?} {}", deepest.get("wreck"), deepest.len());

    // keys that own what they hold
    let mut berths: HashMap<String, Vec<String>> = HashMap::new();
    for (quay, boat) in [("east", "Curlew"), ("west", "Petrel"), ("east", "Gannet")] {
        berths.entry(quay.to_string()).or_default().push(boat.to_string());
    }
    let mut quays: Vec<_> = berths.iter().collect();
    quays.sort();
    println!("{:?}", quays);
}
