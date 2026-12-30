// What a method of an Option hands back holds what its signature says it
// holds: what was in the Option, what was in the argument, or both. And a
// method that asks something of the type in the Option is refused where the
// type has it not, as rustc refuses it.

fn the_other_of_and() {
    let kept;
    {
        let short = String::from("short");
        let first: Option<&str> = Some("long");
        kept = first.and(Some(short.as_str()));
    }
    println!("{:?}", kept);
}

fn both_of_zip() {
    let kept;
    {
        let short = String::from("short");
        let first: Option<u8> = Some(1);
        kept = first.zip(Some(short.as_str()));
    }
    println!("{:?}", kept);
}

fn the_error_of_ok_or() {
    let kept: Result<u8, &str>;
    {
        let short = String::from("short");
        let first: Option<u8> = None;
        kept = first.ok_or(short.as_str());
    }
    println!("{:?}", kept);
}

fn the_default_of_map_or() {
    let kept: &str;
    {
        let short = String::from("short");
        let first: Option<u8> = None;
        kept = first.map_or(short.as_str(), |_| "long");
    }
    println!("{}", kept);
}

fn what_a_transposed_one_held() {
    let kept;
    {
        let short = String::from("short");
        let first: Option<Result<&str, u8>> = Some(Ok(short.as_str()));
        kept = first.transpose();
    }
    println!("{:?}", kept);
}

fn nothing_to_dereference_to() {
    let held = Some(3);
    let _view = held.as_deref();
}

struct Plain;

fn nothing_to_make_one_of() -> Plain {
    let held: Option<Plain> = None;
    held.unwrap_or_default()
}

fn not_a_copy_of_it(plain: &Plain) -> Option<Plain> {
    let held = Some(plain);
    held.copied()
}

fn main() {
    the_other_of_and();
    both_of_zip();
    the_error_of_ok_or();
    the_default_of_map_or();
    what_a_transposed_one_held();
    nothing_to_dereference_to();
    nothing_to_make_one_of();
    not_a_copy_of_it(&Plain);
}
