// What a method of a bool hands back holds what its signature says it
// holds: the value that it was given to hand on.

fn the_value_of_then_some() {
    let kept;
    {
        let short = String::from("short");
        let open = short.len() > 3;
        kept = open.then_some(short.as_str());
    }
    println!("{:?}", kept);
}

fn main() {
    the_value_of_then_some();
}
