// A name with a `mut` in a pattern takes the part that it stands for, also where
// the pattern looks through a reference: and nothing is taken from behind one.

struct Berth {
    name: String,
    depth: i32,
}

fn called(berth: &Berth) -> String {
    let Berth { mut name, mut depth } = berth;
    depth += 1;
    name.push_str(&depth.to_string());
    name
}

fn main() {
    println!("{}", called(&Berth { name: "quay".to_string(), depth: 2 }));
}
