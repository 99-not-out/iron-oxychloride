// What a method of a Result hands back holds what its signature says it
// holds: the value, the error, an argument, or several of them. And a method
// that asks something of a type in the Result is refused where the type has
// it not, as rustc refuses it.

fn the_value_past_map_err() {
    let kept;
    {
        let short = String::from("short");
        let first: Result<&str, u8> = Ok(short.as_str());
        kept = first.map_err(|code| u32::from(code) + 1);
    }
    println!("{:?}", kept);
}

fn the_error_past_map() {
    let kept;
    {
        let short = String::from("short");
        let first: Result<u8, &str> = Err(short.as_str());
        kept = first.map(|count| u32::from(count) + 1);
    }
    println!("{:?}", kept);
}

fn the_error_past_and_then() {
    let kept;
    {
        let short = String::from("short");
        let first: Result<u8, &str> = Err(short.as_str());
        kept = first.and_then(|count| if count > 1 { Ok(count) } else { Err("low") });
    }
    println!("{:?}", kept);
}

fn the_default_of_map_or() {
    let kept: &str;
    {
        let short = String::from("short");
        let first: Result<u8, u8> = Err(4);
        kept = first.map_or(short.as_str(), |_| "long");
    }
    println!("{}", kept);
}

fn what_a_transposed_one_held() {
    let kept;
    {
        let short = String::from("short");
        let first: Result<Option<&str>, u8> = Ok(Some(short.as_str()));
        kept = first.transpose();
    }
    println!("{:?}", kept);
}

fn the_error_as_an_option() {
    let kept;
    {
        let short = String::from("short");
        let first: Result<u8, &str> = Err(short.as_str());
        kept = first.err();
    }
    println!("{:?}", kept);
}

fn nothing_to_dereference_to() {
    let held: Result<u8, u8> = Ok(3);
    let _view = held.as_deref();
}

struct Plain;

fn nothing_to_show_of_the_error() -> u8 {
    let held: Result<u8, Plain> = Err(Plain);
    held.unwrap()
}

fn nothing_to_show_of_the_value() -> u8 {
    let held: Result<Plain, u8> = Ok(Plain);
    held.unwrap_err()
}

fn nothing_to_make_one_of() -> Plain {
    let held: Result<Plain, u8> = Err(2);
    held.unwrap_or_default()
}

fn main() {
    the_value_past_map_err();
    the_error_past_map();
    the_error_past_and_then();
    the_default_of_map_or();
    what_a_transposed_one_held();
    the_error_as_an_option();
    nothing_to_dereference_to();
    nothing_to_show_of_the_error();
    nothing_to_show_of_the_value();
    nothing_to_make_one_of();
}
